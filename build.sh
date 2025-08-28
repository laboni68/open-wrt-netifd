#!/bin/bash
set -ex

cd $SRC/netifd

# Install minimal dependencies
apt-get update && apt-get install -y \
    libjson-c-dev \
    libnl-3-dev \
    libnl-genl-3-dev \
    pkg-config

# Create stub headers for missing OpenWrt dependencies
mkdir -p libubox

cat > libubox/list.h << 'EOF'
#ifndef _LINUX_LIST_H
#define _LINUX_LIST_H

#include <stddef.h>

struct list_head {
    struct list_head *next, *prev;
};

#define LIST_HEAD_INIT(name) { &(name), &(name) }
#define LIST_HEAD(name) struct list_head name = LIST_HEAD_INIT(name)

static inline void INIT_LIST_HEAD(struct list_head *list) {
    list->next = list;
    list->prev = list;
}

static inline void list_add(struct list_head *new, struct list_head *head) {
    new->next = head->next;
    new->prev = head;
    head->next->prev = new;
    head->next = new;
}

static inline void list_del(struct list_head *entry) {
    entry->next->prev = entry->prev;
    entry->prev->next = entry->next;
}

#define list_for_each_entry(pos, head, member) \
    for (pos = (void *)((char *)(head)->next - offsetof(typeof(*pos), member)); \
         &pos->member != (head); \
         pos = (void *)((char *)pos->member.next - offsetof(typeof(*pos), member)))

#endif
EOF

cat > libubox/vlist.h << 'EOF'
#ifndef __LIBUBOX_VLIST_H
#define __LIBUBOX_VLIST_H

#include "list.h"

struct vlist_node {
    struct list_head node;
};

struct vlist_simple_node {
    struct list_head node;
};

struct vlist_tree {
    struct list_head list;
    int version;
};

struct vlist_simple_tree {
    struct list_head list;
    int version;
};

static inline void vlist_simple_init(struct vlist_simple_tree *tree, int offset) {
    INIT_LIST_HEAD(&tree->list);
    tree->version = 0;
}

static inline void vlist_simple_flush(struct vlist_simple_tree *tree) {
    tree->version++;
}

#endif
EOF

cat > libubox/utils.h << 'EOF'
#ifndef __LIBUBOX_UTILS_H
#define __LIBUBOX_UTILS_H

#define ARRAY_SIZE(arr) (sizeof(arr) / sizeof((arr)[0]))

#endif
EOF

cat > libubox/blob.h << 'EOF'
#ifndef __LIBUBOX_BLOB_H
#define __LIBUBOX_BLOB_H

#include <stdint.h>

struct blob_attr {
    uint32_t id_len;
    char data[];
};

static inline void* blob_data(const struct blob_attr *attr) {
    return (void *)attr->data;
}

static inline unsigned int blob_len(const struct blob_attr *attr) {
    return (attr->id_len & 0xffffff) - sizeof(struct blob_attr);
}

#endif
EOF

cat > libubox/blobmsg.h << 'EOF'
#ifndef __LIBUBOX_BLOBMSG_H
#define __LIBUBOX_BLOBMSG_H

#include "blob.h"

#define blobmsg_data(attr) blob_data(attr)
#define blobmsg_data_len(attr) blob_len(attr)

static inline char *blobmsg_get_string(struct blob_attr *attr) {
    return blobmsg_data(attr);
}

#endif
EOF

cat > libubox/avl.h << 'EOF'
#ifndef __LIBUBOX_AVL_H
#define __LIBUBOX_AVL_H

#include <stdbool.h>
#include "list.h"

struct avl_node {
    struct list_head list;
    void *key;
};

struct avl_tree {
    struct list_head list_head;
    int count;
};

#define avl_for_each_element(tree, element, node_member) \
    list_for_each_entry(element, &(tree)->list_head, node_member.list)

#endif
EOF

# Create stub uci_blob.h
cat > uci_blob.h << 'EOF'
#ifndef __UCI_BLOB_H
#define __UCI_BLOB_H

#include <libubox/blob.h>

struct uci_context;
struct uci_section;

struct uci_blob_param_info {
    const char *name;
};

struct uci_blob_param_list {
    const struct uci_blob_param_info *params;
    int n_params;
};

#endif
EOF

# Create minimal netifd.h
cat > netifd.h << 'EOF'
#ifndef __NETIFD_H
#define __NETIFD_H

#include <stdbool.h>

#define DEFAULT_MAIN_PATH "/lib/netifd"
#define DEFAULT_CONFIG_PATH "/etc/config"
#define DEFAULT_HOTPLUG_PATH "/sbin/hotplug-call"
#define DEFAULT_RESOLV_CONF "/tmp/resolv.conf.d/resolv.conf.auto"
#define DEFAULT_BOARD_JSON "/etc/board.json"

extern bool config_init;
extern const char *config_path;

#endif
EOF

# Create minimal device.h
cat > device.h << 'EOF'
#ifndef __NETIFD_DEVICE_H
#define __NETIFD_DEVICE_H

#include <libubox/avl.h>

struct device {
    struct avl_node avl;
    char *ifname;
};

struct device_type {
    const char *name;
};

#endif
EOF

# Create minimal interface.h
cat > interface.h << 'EOF'
#ifndef __NETIFD_INTERFACE_H
#define __NETIFD_INTERFACE_H

#include <libubox/vlist.h>

struct interface {
    char *name;
};

struct interface_ip_settings {
    struct interface *iface;
};

#endif
EOF

# Create a minimal version of utils.c that only includes what we need
cat > utils_minimal.c << 'EOF'
#include <string.h>
#include <stdlib.h>
#include <stdbool.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <alloca.h>

unsigned int parse_netmask_string(const char *str, bool v6)
{
    struct in_addr addr;
    unsigned int ret;
    char *err = NULL;

    if (!strchr(str, '.')) {
        ret = strtoul(str, &err, 0);
        if (err && *err)
            goto error;

        return ret;
    }

    if (v6)
        goto error;

    if (inet_aton(str, &addr) != 1)
        goto error;

    ret = 32;
    for (unsigned int i = 0; i < 32; i++) {
        if (!(addr.s_addr & htonl(1 << i))) {
            ret = i;
            break;
        }
    }

    return ret;

error:
    return ~0;
}

bool split_netmask(char *str, unsigned int *netmask, bool v6)
{
    char *delim = strchr(str, '/');

    if (delim) {
        *(delim++) = 0;

        *netmask = parse_netmask_string(delim, v6);
    }
    return true;
}

int parse_ip_and_netmask(int af, const char *str, void *addr, unsigned int *netmask)
{
    char *astr = alloca(strlen(str) + 1);

    strcpy(astr, str);
    if (!split_netmask(astr, netmask, af == AF_INET6))
        return 0;

    if (af == AF_INET6) {
        if (*netmask > 128)
            return 0;
    } else {
        if (*netmask > 32)
            return 0;
    }

    return inet_pton(af, astr, addr);
}
EOF

# Compile the minimal utils
$CC $CFLAGS -c utils_minimal.c -o utils_minimal.o

# Build the fuzzer with the correct name
$CC $CFLAGS \
    -I$SRC/netifd \
    $SRC/empty-fuzzer.c \
    utils_minimal.o \
    -o $OUT/empty-fuzzer \
    $LIB_FUZZING_ENGINE