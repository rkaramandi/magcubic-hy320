/* Contrast autofocus for the HY320 focus motor.
 * Build on the Pi: arm-linux-gnueabihf-gcc -static -O2 --sysroot=/usr/arm-linux-gnueabihf -o focusclimb focusclimb.c
 * The motor file takes one decimal code: 256+n steps one way, 512+n the other, at most 18 per write.
 * Position is the middle field of the same file. This does not use the factory chart.
 */
#include <errno.h>
#include <fcntl.h>
#include <linux/videodev2.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#define MOTOR "/sys/devices/platform/motor_ctr/motor_ctrl"

static int vfd = -1;
static unsigned char *frame;
static unsigned width, height;
static unsigned last_mean;

static int read_pos(void) {
    char buf[64];
    int fd = open(MOTOR, O_RDONLY);
    if (fd < 0) return -1;
    int n = read(fd, buf, sizeof buf - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = 0;
    int a = 0, b = 0, c = 0;
    if (sscanf(buf, "%d.%d.%d", &a, &b, &c) != 3) return -1;
    return b;
}

static int motor(int dir, int steps) {
    if (steps < 1) steps = 1;
    if (steps > 18) steps = 18;
    char cmd[16];
    int n = snprintf(cmd, sizeof cmd, "%d", dir * 256 + steps);
    int fd = open(MOTOR, O_WRONLY);
    if (fd < 0) return -1;
    if (write(fd, cmd, (size_t)n) != n) {
        close(fd);
        return -1;
    }
    close(fd);
    usleep((useconds_t)(steps * 35000 + 120000));
    return read_pos();
}

static int cam_open(void) {
    vfd = open("/dev/video0", O_RDWR);
    if (vfd < 0) return -1;
    struct v4l2_format fmt;
    memset(&fmt, 0, sizeof fmt);
    fmt.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    fmt.fmt.pix.width = 640;
    fmt.fmt.pix.height = 480;
    fmt.fmt.pix.pixelformat = V4L2_PIX_FMT_YUYV;
    fmt.fmt.pix.field = V4L2_FIELD_NONE;
    if (ioctl(vfd, VIDIOC_S_FMT, &fmt) < 0) return -1;
    width = fmt.fmt.pix.width;
    height = fmt.fmt.pix.height;
    struct v4l2_requestbuffers req;
    memset(&req, 0, sizeof req);
    req.count = 2;
    req.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    req.memory = V4L2_MEMORY_MMAP;
    if (ioctl(vfd, VIDIOC_REQBUFS, &req) < 0) return -1;
    struct v4l2_buffer buf;
    memset(&buf, 0, sizeof buf);
    buf.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    buf.memory = V4L2_MEMORY_MMAP;
    buf.index = 0;
    if (ioctl(vfd, VIDIOC_QUERYBUF, &buf) < 0) return -1;
    frame = mmap(NULL, buf.length, PROT_READ | PROT_WRITE, MAP_SHARED, vfd, buf.m.offset);
    if (frame == MAP_FAILED) return -1;
    if (ioctl(vfd, VIDIOC_QBUF, &buf) < 0) return -1;
    int type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    if (ioctl(vfd, VIDIOC_STREAMON, &type) < 0) return -1;
    return 0;
}

static unsigned contrast(void) {
    struct v4l2_buffer buf;
    memset(&buf, 0, sizeof buf);
    buf.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    buf.memory = V4L2_MEMORY_MMAP;
    buf.index = 0;
    if (ioctl(vfd, VIDIOC_DQBUF, &buf) < 0) return 0;
    unsigned long long acc = 0, sum = 0, n = 0;
    unsigned x0 = width / 5, x1 = width - x0;
    unsigned y0 = height / 5, y1 = height - y0;
    for (unsigned y = y0; y + 2 < y1; y += 2) {
        for (unsigned x = x0; x + 2 < x1; x += 2) {
            unsigned i = (y * width + x) * 2;
            int yv = frame[i];
            int dx = frame[i + 4] - yv;
            int dy = frame[((y + 2) * width + x) * 2] - yv;
            if (dx < 0) dx = -dx;
            if (dy < 0) dy = -dy;
            acc += (unsigned)(dx + dy);
            sum += (unsigned)yv;
            n++;
        }
    }
    last_mean = n ? (unsigned)(sum / n) : 0;
    if (ioctl(vfd, VIDIOC_QBUF, &buf) < 0) return 0;
    return (unsigned)(acc / 1000);
}

static unsigned settle(void) {
    contrast();
    return contrast();
}

int main(void) {
    int origin = read_pos();
    if (origin < 0) {
        perror("motor");
        return 1;
    }
    if (cam_open() < 0) {
        perror("camera");
        return 1;
    }
    unsigned c0 = settle();
    printf("origin %d mean %u contrast %u\n", origin, last_mean, c0);
    if (last_mean < 12) {
        printf("scene too dark\n");
        return 2;
    }
    int upos = motor(1, 8);
    unsigned cu = settle();
    unsigned mu = last_mean;
    motor(2, 8);
    int dpos = motor(2, 8);
    unsigned cd = settle();
    unsigned md = last_mean;
    int home = motor(1, 8);
    printf("up %d mean %u contrast %u\n", upos, mu, cu);
    printf("down %d mean %u contrast %u\n", dpos, md, cd);
    printf("returned %d\n", home);
    int dir = 0;
    if (cu > c0 + c0 / 40 && cu >= cd) dir = 1;
    else if (cd > c0 + c0 / 40) dir = 2;
    int bestpos = read_pos();
    unsigned bestc = settle();
    if (dir == 0) {
        printf("best %d contrast %u held\n", bestpos, bestc);
        return 0;
    }
    int start = bestpos;
    int worse = 0;
    for (int i = 0; i < 10 && worse < 2; i++) {
        int pos = motor(dir, 4);
        if (pos < 0) break;
        if (pos > start + 48 || pos < start - 48) break;
        unsigned c = settle();
        printf("step %d mean %u contrast %u\n", pos, last_mean, c);
        if (c > bestc) {
            bestc = c;
            bestpos = pos;
            worse = 0;
        } else {
            worse++;
        }
    }
    int cur = read_pos();
    int guard = 0;
    while (cur >= 0 && cur != bestpos && guard++ < 8) {
        int delta = cur > bestpos ? cur - bestpos : bestpos - cur;
        if (delta > 18) delta = 18;
        cur = motor(cur > bestpos ? 2 : 1, delta);
    }
    unsigned fin = settle();
    printf("best %d contrast %u final %d mean %u contrast %u\n",
            bestpos, bestc, read_pos(), last_mean, fin);
    return 0;
}
