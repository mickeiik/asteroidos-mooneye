/*
 * Turn Wi-Fi power save on or off (like "iw dev IF set power_save on|off"),
 * or print it. The image has no iw; this speaks nl80211 directly.
 *
 *   wifi-powersave IF            print on/off
 *   wifi-powersave IF on|off     set it
 */
#include <errno.h>
#include <linux/genetlink.h>
#include <linux/netlink.h>
#include <linux/nl80211.h>
#include <net/if.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

struct msg {
	struct nlmsghdr n;
	struct genlmsghdr g;
	char buf[256];
};

static void put_attr(struct msg *m, uint16_t type, const void *data, uint16_t len)
{
	struct nlattr *a = (struct nlattr *)((char *)m + NLMSG_ALIGN(m->n.nlmsg_len));
	a->nla_type = type;
	a->nla_len = NLA_HDRLEN + len;
	memcpy((char *)a + NLA_HDRLEN, data, len);
	m->n.nlmsg_len = NLMSG_ALIGN(m->n.nlmsg_len) + NLA_ALIGN(a->nla_len);
}

/* Send m, read one reply into r. Returns the netlink error (0 = ok) or 1 for a data reply. */
static int talk(int fd, struct msg *m, char *r, int rsize)
{
	static uint32_t seq;
	m->n.nlmsg_seq = ++seq;
	if (send(fd, m, m->n.nlmsg_len, 0) < 0)
		return -errno;
	int n = recv(fd, r, rsize, 0);
	if (n < (int)sizeof(struct nlmsghdr))
		return -EIO;
	struct nlmsghdr *h = (struct nlmsghdr *)r;
	if (h->nlmsg_type == NLMSG_ERROR)
		return ((struct nlmsgerr *)NLMSG_DATA(h))->error;
	return 1;
}

static struct nlattr *find_attr(char *r, uint16_t type)
{
	struct nlmsghdr *h = (struct nlmsghdr *)r;
	char *p = (char *)NLMSG_DATA(h) + GENL_HDRLEN;
	char *end = r + h->nlmsg_len;
	while (p + NLA_HDRLEN <= end) {
		struct nlattr *a = (struct nlattr *)p;
		if (a->nla_len < NLA_HDRLEN)
			break;
		if ((a->nla_type & NLA_TYPE_MASK) == type)
			return a;
		p += NLA_ALIGN(a->nla_len);
	}
	return NULL;
}

static void init(struct msg *m, uint16_t family, uint8_t cmd, uint16_t flags)
{
	memset(m, 0, sizeof *m);
	m->n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN);
	m->n.nlmsg_type = family;
	m->n.nlmsg_flags = NLM_F_REQUEST | flags;
	m->g.cmd = cmd;
	m->g.version = 1;
}

int main(int argc, char **argv)
{
	if (argc < 2) {
		fprintf(stderr, "usage: %s IF [on|off]\n", argv[0]);
		return 2;
	}
	uint32_t ifindex = if_nametoindex(argv[1]);
	if (!ifindex) {
		fprintf(stderr, "no interface %s\n", argv[1]);
		return 1;
	}
	int fd = socket(AF_NETLINK, SOCK_RAW | SOCK_CLOEXEC, NETLINK_GENERIC);
	struct sockaddr_nl sa = { .nl_family = AF_NETLINK };
	if (fd < 0 || bind(fd, (struct sockaddr *)&sa, sizeof sa) < 0) {
		perror("netlink");
		return 1;
	}

	struct msg m;
	char r[4096];
	init(&m, GENL_ID_CTRL, CTRL_CMD_GETFAMILY, 0);
	put_attr(&m, CTRL_ATTR_FAMILY_NAME, "nl80211", 8);
	struct nlattr *a;
	if (talk(fd, &m, r, sizeof r) != 1 || !(a = find_attr(r, CTRL_ATTR_FAMILY_ID))) {
		fprintf(stderr, "nl80211 not found\n");
		return 1;
	}
	uint16_t family = *(uint16_t *)((char *)a + NLA_HDRLEN);

	if (argc >= 3) {
		uint32_t state = strcmp(argv[2], "on") == 0 ? NL80211_PS_ENABLED : NL80211_PS_DISABLED;
		init(&m, family, NL80211_CMD_SET_POWER_SAVE, NLM_F_ACK);
		put_attr(&m, NL80211_ATTR_IFINDEX, &ifindex, 4);
		put_attr(&m, NL80211_ATTR_PS_STATE, &state, 4);
		int err = talk(fd, &m, r, sizeof r);
		if (err != 0) {
			fprintf(stderr, "set power save: %s\n", strerror(-err));
			return 1;
		}
	}

	init(&m, family, NL80211_CMD_GET_POWER_SAVE, 0);
	put_attr(&m, NL80211_ATTR_IFINDEX, &ifindex, 4);
	if (talk(fd, &m, r, sizeof r) != 1 || !(a = find_attr(r, NL80211_ATTR_PS_STATE))) {
		fprintf(stderr, "get power save failed\n");
		return 1;
	}
	printf("%s power save: %s\n", argv[1],
	       *(uint32_t *)((char *)a + NLA_HDRLEN) == NL80211_PS_ENABLED ? "on" : "off");
	return 0;
}
