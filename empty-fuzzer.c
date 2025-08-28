#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
#include <arpa/inet.h>
#include <alloca.h>
#include <netinet/in.h>
#include <stdio.h>

// From utils.c
unsigned int parse_netmask_string(const char *str, bool v6);
bool split_netmask(char *str, unsigned int *netmask, bool v6);
int parse_ip_and_netmask(int af, const char *str, void *addr, unsigned int *netmask);

// Helper to create a mutable string from fuzzer input
static char* create_mutable_string(const uint8_t *data, size_t size) {
    char *str = malloc(size + 1);
    if (!str) return NULL;
    memcpy(str, data, size);
    str[size] = '\0';
    return str;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
    printf("Hello world\n");
    
    if (size == 0) {
        return 0;
    }

    // Use first byte to determine IPv4 vs IPv6
    bool v6 = (size > 0) ? (data[0] & 0x01) : false;
    
    // Skip the flag byte for actual string data
    const uint8_t *str_data = (size > 1) ? data + 1 : data;
    size_t str_size = (size > 1) ? size - 1 : size;

    // Test parse_netmask_string
    {
        char *str = create_mutable_string(str_data, str_size);
        if (str) {
            unsigned int netmask = parse_netmask_string(str, v6);
            // Validate result is within expected range
            if (v6) {
                if (netmask > 128 && netmask != ~0U) {
                    // This would be an error
                }
            } else {
                if (netmask > 32 && netmask != ~0U) {
                    // This would be an error
                }
            }
            free(str);
        }
    }

    // Test split_netmask
    {
        char *str = create_mutable_string(str_data, str_size);
        if (str) {
            unsigned int netmask = v6 ? 128 : 32;
            bool result = split_netmask(str, &netmask, v6);
            
            // The function modifies the string, so we can check if it found a delimiter
            if (result) {
                // Validate netmask is within range
                if (v6 && netmask > 128 && netmask != ~0U) {
                    // Error condition
                } else if (!v6 && netmask > 32 && netmask != ~0U) {
                    // Error condition
                }
            }
            free(str);
        }
    }

    // Test parse_ip_and_netmask
    {
        char *str = create_mutable_string(str_data, str_size);
        if (str) {
            int af = v6 ? AF_INET6 : AF_INET;
            unsigned int netmask = v6 ? 128 : 32;
            
            if (v6) {
                struct in6_addr addr6;
                int ret = parse_ip_and_netmask(af, str, &addr6, &netmask);
                if (ret > 0) {
                    // Successfully parsed, validate the address
                    char buf[INET6_ADDRSTRLEN];
                    inet_ntop(AF_INET6, &addr6, buf, sizeof(buf));
                }
            } else {
                struct in_addr addr4;
                int ret = parse_ip_and_netmask(af, str, &addr4, &netmask);
                if (ret > 0) {
                    // Successfully parsed, validate the address
                    char buf[INET_ADDRSTRLEN];
                    inet_ntop(AF_INET, &addr4, buf, sizeof(buf));
                }
            }
            free(str);
        }
    }

    // Test various malformed inputs
    if (str_size > 0) {
        // Test with multiple slashes
        char *multi_slash = malloc(str_size + 10);
        if (multi_slash) {
            memcpy(multi_slash, str_data, str_size);
            multi_slash[str_size] = '/';
            multi_slash[str_size + 1] = '/';
            multi_slash[str_size + 2] = '2';
            multi_slash[str_size + 3] = '4';
            multi_slash[str_size + 4] = '\0';
            
            unsigned int netmask = 32;
            split_netmask(multi_slash, &netmask, false);
            free(multi_slash);
        }

        // Test with very long netmask string
        char *long_netmask = malloc(str_size + 100);
        if (long_netmask) {
            memcpy(long_netmask, str_data, str_size);
            long_netmask[str_size] = '/';
            for (int i = 1; i < 50; i++) {
                long_netmask[str_size + i] = '9';
            }
            long_netmask[str_size + 50] = '\0';
            
            parse_netmask_string(long_netmask + str_size + 1, v6);
            free(long_netmask);
        }
    }

    return 0;
}