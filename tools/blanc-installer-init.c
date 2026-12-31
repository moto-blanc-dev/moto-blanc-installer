/*
 * blanc-installer-init.c
 *
 * Minimal PID 1 initramfs binary for the Motorola Razr Fold (blanc) live Linux
 * installer. Discovers Android `super` on UFS, parses liblp metadata to locate
 * the read-only `installer` EROFS logical partition, attaches it via a read-only
 * loop device, mounts EROFS + tmpfs overlayfs as `/newroot`, and switch_roots
 * into systemd without requiring busybox, udev, or shared libraries.
 *
 * Host self-test mode:
 *   blanc-installer-init --inspect <super_image_or_dev> <partition_name>
 */

#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/loop.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#define LP_GEOMETRY_MAGIC   0x616c4467U /* "gDla" */
#define LP_HEADER_MAGIC     0x414C5030U /* "0PLA" */
#define LP_GEOMETRY_OFF     0x1000ULL
#define LP_GEOMETRY_BAK_OFF 0x2000ULL
#define LP_PRIMARY_HDR_OFF  0x3000ULL
#define LP_TARGET_LINEAR    0U

static int kmsg_fd = -1;

static void log_msg(const char *prio, const char *fmt, ...) {
    char buf[512];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    if (n < 0) return;

    if (kmsg_fd >= 0) {
        char line[560];
        int m = snprintf(line, sizeof(line), "<%s>blanc-installer-init: %s\n", prio, buf);
        if (m > 0) (void)write(kmsg_fd, line, (size_t)m);
    }
    fprintf(stderr, "blanc-installer-init: %s\n", buf);
}

static uint16_t rd_le16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static uint32_t rd_le32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static uint64_t rd_le64(const uint8_t *p) {
    return (uint64_t)rd_le32(p) | ((uint64_t)rd_le32(p + 4) << 32);
}

static int pread_full(int fd, void *buf, size_t len, off_t off) {
    uint8_t *p = (uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t r = pread(fd, p + done, len - done, off + (off_t)done);
        if (r < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (r == 0) return -1;
        done += (size_t)r;
    }
    return 0;
}

static int parse_lp_slot(int fd, uint64_t hdr_off, const char *part_name,
                         uint64_t *out_psec, uint64_t *out_nsec) {
    uint8_t hdr[256];
    if (pread_full(fd, hdr, sizeof(hdr), (off_t)hdr_off) < 0)
        return -1;

    uint32_t hmagic = rd_le32(hdr + 0);
    if (hmagic != LP_HEADER_MAGIC)
        return -1;

    uint32_t hsz = rd_le32(hdr + 8);
    uint32_t tbl_sz = rd_le32(hdr + 44);
    uint32_t p_off = rd_le32(hdr + 80);
    uint32_t p_num = rd_le32(hdr + 84);
    uint32_t p_esz = rd_le32(hdr + 88);
    uint32_t e_off = rd_le32(hdr + 92);
    uint32_t e_num = rd_le32(hdr + 96);
    uint32_t e_esz = rd_le32(hdr + 100);

    if (hsz < 104 || tbl_sz == 0 || tbl_sz > 4 * 1024 * 1024)
        return -1;
    if (p_esz < 52 || e_esz < 24)
        return -1;

    uint8_t *tbl = (uint8_t *)malloc(tbl_sz);
    if (!tbl)
        return -1;

    int rc = -1;
    if (pread_full(fd, tbl, tbl_sz, (off_t)(hdr_off + hsz)) == 0) {
        for (uint32_t i = 0; i < p_num; i++) {
            uint64_t po = (uint64_t)p_off + (uint64_t)i * p_esz;
            if (po + p_esz > tbl_sz) break;

            char name[37];
            memcpy(name, tbl + po, 36);
            name[36] = '\0';
            if (strcmp(name, part_name) != 0)
                continue;

            uint32_t first_e = rd_le32(tbl + po + 40);
            uint32_t num_e = rd_le32(tbl + po + 44);
            if (num_e != 1 || first_e >= e_num) {
                log_msg("3", "partition '%s' unsupported extent count=%u", part_name, num_e);
                break;
            }

            uint64_t eo = (uint64_t)e_off + (uint64_t)first_e * e_esz;
            if (eo + e_esz > tbl_sz) break;

            uint64_t nsec = rd_le64(tbl + eo + 0);
            uint32_t etype = rd_le32(tbl + eo + 8);
            uint64_t psec = rd_le64(tbl + eo + 12);
            if (etype != LP_TARGET_LINEAR || nsec == 0) {
                log_msg("3", "partition '%s' non-linear extent type=%u", part_name, etype);
                break;
            }

            *out_psec = psec;
            *out_nsec = nsec;
            rc = 0;
            break;
        }
    }
    free(tbl);
    return rc;
}

static int find_lp_extent(const char *super_path, const char *part_name,
                          uint64_t *out_psec, uint64_t *out_nsec) {
    int fd = open(super_path, O_RDONLY);
    if (fd < 0) {
        log_msg("3", "open(%s) failed: %s", super_path, strerror(errno));
        return -1;
    }

    uint8_t geom[64];
    int geom_ok = 0;
    const uint64_t geom_offs[2] = { LP_GEOMETRY_OFF, LP_GEOMETRY_BAK_OFF };
    for (int i = 0; i < 2; i++) {
        if (pread_full(fd, geom, sizeof(geom), (off_t)geom_offs[i]) == 0 &&
            rd_le32(geom + 0) == LP_GEOMETRY_MAGIC) {
            geom_ok = 1;
            break;
        }
    }
    if (!geom_ok) {
        log_msg("3", "invalid liblp geometry magic on %s", super_path);
        close(fd);
        return -1;
    }

    uint32_t max_sz = rd_le32(geom + 40);
    uint32_t slots = rd_le32(geom + 44);
    if (max_sz == 0) max_sz = 65536;
    if (slots == 0) slots = 2;

    uint64_t candidates[4];
    int ncand = 0;
    candidates[ncand++] = LP_PRIMARY_HDR_OFF;
    if (slots > 1)
        candidates[ncand++] = LP_PRIMARY_HDR_OFF + max_sz;
    candidates[ncand++] = LP_PRIMARY_HDR_OFF + (uint64_t)max_sz * slots;
    if (slots > 1)
        candidates[ncand++] = LP_PRIMARY_HDR_OFF + (uint64_t)max_sz * (slots + 1);

    int rc = -1;
    for (int i = 0; i < ncand; i++) {
        if (parse_lp_slot(fd, candidates[i], part_name, out_psec, out_nsec) == 0) {
            rc = 0;
            break;
        }
    }
    close(fd);
    return rc;
}

static int find_super_dev(char *out_dev, size_t out_sz) {
    for (int attempt = 0; attempt < 200; attempt++) {
        DIR *d = opendir("/sys/class/block");
        if (d) {
            struct dirent *ent;
            while ((ent = readdir(d)) != NULL) {
                if (ent->d_name[0] == '.') continue;
                char uevent_path[300];
                snprintf(uevent_path, sizeof(uevent_path),
                         "/sys/class/block/%s/uevent", ent->d_name);
                FILE *f = fopen(uevent_path, "r");
                if (!f) continue;

                char line[256];
                char devname[128] = "";
                int is_super = 0;
                while (fgets(line, sizeof(line), f)) {
                    size_t l = strlen(line);
                    while (l > 0 && (line[l - 1] == '\n' || line[l - 1] == '\r'))
                        line[--l] = '\0';
                    if (strcmp(line, "PARTNAME=super") == 0)
                        is_super = 1;
                    else if (strncmp(line, "DEVNAME=", 8) == 0)
                        snprintf(devname, sizeof(devname), "%s", line + 8);
                }
                fclose(f);

                if (is_super && devname[0] != '\0') {
                    snprintf(out_dev, out_sz, "/dev/%s", devname);
                    closedir(d);
                    struct stat st;
                    if (stat(out_dev, &st) == 0 && S_ISBLK(st.st_mode))
                        return 0;
                    break;
                }
            }
            closedir(d);
        }
        usleep(100000); /* 100 ms */
    }
    return -1;
}

static int attach_loop_ro(const char *backing_dev, uint64_t offset, uint64_t sizelimit,
                          char *out_loop, size_t out_sz) {
    int idx = 0;
    int ctl = open("/dev/loop-control", O_RDWR);
    if (ctl >= 0) {
        int r = ioctl(ctl, LOOP_CTL_GET_FREE);
        if (r >= 0) idx = r;
        close(ctl);
    }

    snprintf(out_loop, out_sz, "/dev/loop%d", idx);
    int backing_fd = open(backing_dev, O_RDONLY);
    if (backing_fd < 0) {
        log_msg("3", "open(%s) failed: %s", backing_dev, strerror(errno));
        return -1;
    }

    int loop_fd = open(out_loop, O_RDWR);
    if (loop_fd < 0) {
        log_msg("3", "open(%s) failed: %s", out_loop, strerror(errno));
        close(backing_fd);
        return -1;
    }

    if (ioctl(loop_fd, LOOP_SET_FD, backing_fd) < 0) {
        log_msg("3", "LOOP_SET_FD(%s) failed: %s", out_loop, strerror(errno));
        close(loop_fd);
        close(backing_fd);
        return -1;
    }

    struct loop_info64 li;
    memset(&li, 0, sizeof(li));
    li.lo_offset = offset;
    li.lo_sizelimit = sizelimit;
    li.lo_flags = LO_FLAGS_READ_ONLY;
    snprintf((char *)li.lo_file_name, LO_NAME_SIZE, "super:installer");

    if (ioctl(loop_fd, LOOP_SET_STATUS64, &li) < 0) {
        log_msg("3", "LOOP_SET_STATUS64(%s) failed: %s", out_loop, strerror(errno));
        (void)ioctl(loop_fd, LOOP_CLR_FD, 0);
        close(loop_fd);
        close(backing_fd);
        return -1;
    }

    close(loop_fd);
    close(backing_fd);
    return 0;
}

static void fail_halt(const char *reason) {
    log_msg("2", "FATAL: %s (rebooting in 10s)", reason);
    sleep(10);
    sync();
    reboot(RB_AUTOBOOT);
    for (;;) pause();
}

static void ensure_dir(const char *path, mode_t mode) {
    if (mkdir(path, mode) < 0 && errno != EEXIST)
        log_msg("4", "mkdir(%s): %s", path, strerror(errno));
}

int main(int argc, char **argv) {
    if (argc == 4 && strcmp(argv[1], "--inspect") == 0) {
        uint64_t psec = 0, nsec = 0;
        if (find_lp_extent(argv[2], argv[3], &psec, &nsec) != 0) {
            fprintf(stderr, "Partition '%s' not found in %s\n", argv[3], argv[2]);
            return 1;
        }
        printf("partition=%s start_sec=%llu num_sec=%llu offset=%llu size=%llu\n",
               argv[3],
               (unsigned long long)psec,
               (unsigned long long)nsec,
               (unsigned long long)(psec * 512ULL),
               (unsigned long long)(nsec * 512ULL));
        return 0;
    }

    ensure_dir("/dev", 0755);
    ensure_dir("/proc", 0555);
    ensure_dir("/sys", 0555);
    ensure_dir("/run", 0755);
    ensure_dir("/newroot", 0755);

    (void)mount("devtmpfs", "/dev", "devtmpfs", MS_NOSUID, "mode=0755");
    kmsg_fd = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);

    if (mount("proc", "/proc", "proc", MS_NOSUID | MS_NOEXEC | MS_NODEV, NULL) < 0 && errno != EBUSY)
        fail_halt("mount /proc failed");
    if (mount("sysfs", "/sys", "sysfs", MS_NOSUID | MS_NOEXEC | MS_NODEV, NULL) < 0 && errno != EBUSY)
        fail_halt("mount /sys failed");
    if (mount("tmpfs", "/run", "tmpfs", MS_NOSUID | MS_NODEV, "mode=0755") < 0)
        fail_halt("mount /run failed");

    log_msg("6", "locating Android super partition on UFS...");
    char super_dev[160];
    if (find_super_dev(super_dev, sizeof(super_dev)) < 0)
        fail_halt("PARTNAME=super block device not found within 20s");
    log_msg("6", "found super at %s", super_dev);

    uint64_t psec = 0, nsec = 0;
    if (find_lp_extent(super_dev, "installer", &psec, &nsec) < 0)
        fail_halt("logical partition 'installer' not found in super");

    uint64_t offset = psec * 512ULL;
    uint64_t sizelimit = nsec * 512ULL;
    log_msg("6", "super:installer extent start_sec=%llu num_sec=%llu (%llu MiB)",
            (unsigned long long)psec,
            (unsigned long long)nsec,
            (unsigned long long)(sizelimit / (1024ULL * 1024ULL)));

    char loop_dev[64];
    if (attach_loop_ro(super_dev, offset, sizelimit, loop_dev, sizeof(loop_dev)) < 0)
        fail_halt("failed to attach super:installer to loop device");

    ensure_dir("/run/installer-ro", 0755);
    ensure_dir("/run/installer-rw", 0755);

    if (mount(loop_dev, "/run/installer-ro", "erofs", MS_RDONLY, NULL) < 0) {
        log_msg("3", "mount(%s -> /run/installer-ro, erofs) failed: %s", loop_dev, strerror(errno));
        fail_halt("erofs mount failed");
    }

    if (mount("tmpfs", "/run/installer-rw", "tmpfs", 0, "size=50%,mode=0755") < 0) {
        log_msg("3", "mount tmpfs /run/installer-rw failed: %s", strerror(errno));
        fail_halt("tmpfs upper mount failed");
    }
    ensure_dir("/run/installer-rw/upper", 0755);
    ensure_dir("/run/installer-rw/work", 0755);

    if (mount("overlay", "/newroot", "overlay", 0,
              "lowerdir=/run/installer-ro,upperdir=/run/installer-rw/upper,workdir=/run/installer-rw/work") < 0) {
        log_msg("3", "mount overlay /newroot failed: %s", strerror(errno));
        fail_halt("overlayfs mount failed");
    }

    log_msg("6", "mounted EROFS + overlayfs; switching root to systemd");

    (void)mount("/dev", "/newroot/dev", NULL, MS_MOVE, NULL);
    (void)mount("/proc", "/newroot/proc", NULL, MS_MOVE, NULL);
    (void)mount("/sys", "/newroot/sys", NULL, MS_MOVE, NULL);
    (void)mount("/run", "/newroot/run", NULL, MS_MOVE, NULL);

    if (kmsg_fd >= 0) {
        close(kmsg_fd);
        kmsg_fd = -1;
    }

    (void)unlink("/init");

    if (chdir("/newroot") < 0)
        fail_halt("chdir(/newroot) failed");
    if (mount(".", "/", NULL, MS_MOVE, NULL) < 0)
        fail_halt("MS_MOVE /newroot -> / failed");
    if (chroot(".") < 0)
        fail_halt("chroot(.) failed");
    if (chdir("/") < 0)
        fail_halt("chdir(/) failed");

    char *init_argv[] = { "/sbin/init", NULL };
    execv("/sbin/init", init_argv);
    char *alt_argv[] = { "/usr/lib/systemd/systemd", NULL };
    execv("/usr/lib/systemd/systemd", alt_argv);

    fail_halt("execv systemd failed");
    return 1;
}
