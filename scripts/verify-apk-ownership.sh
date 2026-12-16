#!/usr/bin/env bash
set -euo pipefail

# 从最终 APK 读取所有目录和文件的 ACL。脚本正文也可能包含相同的字段名。
image="${OPENWRT_APK_BUILD_IMAGE:-alpine:edge}"
docker run --rm -i --network=none "$image" apk --allow-untrusted adbdump /dev/stdin |
	awk '
		/^paths:/ { paths = 1; next }
		/^[^[:space:]]/ { paths = 0 }
		!paths { next }
		$NF == "acl:" { entries++ }
		$1 == "user:" { users++; if ($2 != "root") invalid++ }
		$1 == "group:" { groups++; if ($2 != "root") invalid++ }
		END {
			if (!entries || entries != users || entries != groups || invalid) {
				print "APK 文件和目录必须全部归 root:root 所有，且每项都必须包含完整的 ACL。" > "/dev/stderr"
				exit 1
			}
			printf "APK 所有权检查通过，共 %d 项。\n", entries
		}
	'
