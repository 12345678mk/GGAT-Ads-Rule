#!/system/bin/sh
# GGAT 采集器（独立脚本）—— 抓广告域名 → 自动上传到你的 GitHub 仓库
#
# 放在模块之外也能跑（默认 /sdcard/Download/ggat-collector.sh），只依赖 root + tcpdump + curl。
# 模块只是它的一个「消费者」：可选地把抓到的域名直接写进模块规则段 #源(local)。
#
# 作用：
#   1) 被动抓取设备上的 DNS 查询，找出「基础源没拦、但 App 真的访问过」的域名
#   2) 人工/自动挑选后加入待发布队列
#   3) 直接把清单推送到你的 GitHub 仓库（GGAT-Ads-Rule），模块作为扩展源订阅它
#
# 用法：
#   ggat-collector.sh auto [秒数]       一键：抓取 → 全量入队 → 上传 GitHub 仓库
#   ggat-collector.sh watch [秒数] [主域]  抓 DNS 并列出候选（可选按主域过滤，如 taobao.com）
#   ggat-collector.sh watch-app 包名 [秒]  只看该 App 相关域（用 iptables 统计辅助过滤）
#   ggat-collector.sh list                 看仓库当前清单（本地缓存）
#   ggat-collector.sh pending              看待发布队列
#   ggat-collector.sh add 域名...          加入待发布
#   ggat-collector.sh rm 域名...           从待发布移除
#   ggat-collector.sh publish              推送到 GitHub 仓库
#   ggat-collector.sh sync                 从仓库拉取最新清单到本地缓存
#   ggat-collector.sh status               总览
#
# 依赖：root、curl、tcpdump、busybox

MODDIR="/data/adb/modules/GGAT_10007"
WORK="$MODDIR/.collector"
CACHE="$WORK/repo_domains.txt"
PENDING="$WORK/pending.txt"
REMOVED="$WORK/removed.txt"
CAPTURE="$WORK/capture.txt"
TOKEN_FILE="$MODDIR/.gh_token"

REPO_OWNER="${GGAT_REPO_OWNER:-12345678mk}"
REPO_NAME="${GGAT_REPO_NAME:-GGAT-Ads-Rule}"
REPO_PATH="${GGAT_REPO_PATH:-Filters/GGAT-Ads-Rule-hosts.txt}"
REPO_BRANCH="${GGAT_REPO_BRANCH:-main}"
API="https://api.github.com"

BB="/data/adb/ksu/bin/busybox"
[ -x "$BB" ] || BB="$(command -v busybox)"
export PATH="/system/bin:$PATH"

mkdir -p "$WORK" 2>/dev/null
[ -f "$PENDING" ] || : > "$PENDING"
[ -f "$REMOVED" ] || : > "$REMOVED"

CURL="curl"
command -v curl >/dev/null 2>&1 || CURL=""

say() { echo "$*"; }
die() { echo "[错误] $*" >&2; exit 1; }

need_root() {
	[ "$(id -u)" = "0" ] || die "需要 root"
}

gh_token() {
	if [ -n "$GH_TOKEN" ]; then printf '%s' "$GH_TOKEN"; return; fi
	if [ -f "$TOKEN_FILE" ]; then $BB cat "$TOKEN_FILE" 2>/dev/null | $BB tr -d ' \r\n'; return; fi
	if [ -f "$HOME/.ggat_token" ]; then $BB cat "$HOME/.ggat_token" 2>/dev/null | $BB tr -d ' \r\n'; return; fi
	printf ''
}

# ---------- 工具 ----------

# 基础源里已有的域名（Host/all + 各源段），用于判断「是不是已经被拦了」
known_domains() {
	$BB awk '/^0\.0\.0\.0[[:space:]]+/ {print $2}' "$MODDIR/Host/all" 2>/dev/null | $BB sort -u
}

# 白名单（放行）域名
wl_domains() {
	$BB awk '
		{ d=$0; gsub(/^[[:space:]]+|[[:space:]]+$/, "", d)
		  if (d ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+[[:space:]]+/) sub(/^[0-9.]+[[:space:]]+/, "", d)
		  sub(/^@@\|\|/, "", d); sub(/\^.*$/, "", d); sub(/^[a-z]+:\/\//, "", d); sub(/\/.*$/, "", d)
		  if (d ~ /^[a-z0-9.-]+\.[a-z]{2,}$/) print tolower(d) }
	' "$MODDIR/放行白名单.prop" 2>/dev/null | $BB sort -u
}

# ---------- 抓取 DNS 查询 ----------

watch_dns() {
	need_root
	local secs="${1:-60}" suffix="${2:-}"
	local out="$WORK/candidates.txt"
	: > "$CAPTURE"

	say "开始抓取 DNS 查询 ${secs} 秒…（把你要观察的 App 打开并刷一刷）"
	if command -v tcpdump >/dev/null 2>&1; then
		timeout "$secs" tcpdump -i any -nn -l -s 0 'udp port 53 or tcp port 53' > "$CAPTURE" 2>/dev/null &
		_TPID=$!
		sleep "$secs"
		kill "$_TPID" 2>/dev/null
	else
		say "[提示] 没有 tcpdump，改为读取 netd 日志"
		timeout "$secs" logcat -d -s netd > "$CAPTURE" 2>/dev/null
	fi

	# 提取域名：切词 -> 去尾部标点 -> 正则校验 -> 排除反向解析
	$BB tr ' \t()[]<>,"' '\n\n\n\n\n\n\n\n\n' < "$CAPTURE" 2>/dev/null \
		| $BB sed 's/[?:.,;]*$//' \
		| $BB grep -E '^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$' \
		| $BB tr 'A-Z' 'a-z' \
		| $BB grep -v -E '\.(arpa|local|localdomain|onion)$' \
		| $BB sort | $BB uniq -c | $BB awk '{c[$2]=$1} END{for(d in c) print c[d], d}' | $BB sort -rn > "$WORK/seen.txt"

	local knownf="$WORK/known.txt" wlf="$WORK/wl.txt"
	known_domains > "$knownf"
	wl_domains > "$wlf"

	# 候选 = 抓到过、但基础源未覆盖、也不在白名单；可选按主域后缀过滤
	$BB awk '{print $2}' "$WORK/seen.txt" | $BB sort -u > "$WORK/seen_u.txt"
	local pool="$WORK/seen_u.txt"
	if [ -n "$suffix" ]; then
		$BB grep -F "$suffix" "$WORK/seen_u.txt" > "$pool" 2>/dev/null || : > "$pool"
		say "已按主域过滤：$suffix"
	fi
	$BB comm -23 "$pool" "$knownf" 2>/dev/null | $BB comm -23 - "$wlf" 2>/dev/null > "$out"

	# 带出现次数输出
	$BB awk 'NR==FNR{c[$2]=$1; next} { if (c[$0]) print c[$0], $0 }' "$WORK/seen.txt" "$out" > "$WORK/cand_cnt.txt" 2>/dev/null

	local seen_n cand_n
	seen_n=$($BB wc -l < "$WORK/seen_u.txt" | $BB tr -d ' ')
	cand_n=$($BB wc -l < "$out" | $BB tr -d ' ')
	say ""
	say "抓到域名 $seen_n 个，其中基础源未覆盖的候选：$cand_n 个"
	say "候选清单：$out"
	say ""
	say "---- 候选（按出现次数，最多 60 条）----"
	head -n 60 "$WORK/cand_cnt.txt"
	say "----"
	say "把要补充的域名加进队列： ggat-collector.sh add <域名>"
	say "或直接全加：                 ggat-collector.sh add-all"
}

add_all() {
	need_root
	local f="$WORK/candidates.txt"
	[ -f "$f" ] || die "还没有候选，先跑 watch"
	$BB cat "$f" >> "$PENDING"
	$BB sort -u "$PENDING" -o "$PENDING" 2>/dev/null || $BB sort -u "$PENDING" > "$PENDING.tmp" && $BB mv -f "$PENDING.tmp" "$PENDING"
	say "已加入队列，当前 $(( $($BB wc -l < "$PENDING" | $BB tr -d ' ') )) 条"
}

add_domains() {
	need_root
	local d
	for d in "$@"; do
		d=$(printf '%s' "$d" | $BB tr 'A-Z' 'a-z' | $BB sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
		case "$d" in
			*.*) echo "$d" >> "$PENDING"
				$BB grep -vxF "$d" "$REMOVED" > "$REMOVED.tmp" 2>/dev/null
				$BB mv -f "$REMOVED.tmp" "$REMOVED" 2>/dev/null ;;
			*) say "跳过（不像域名）：$d" ;;
		esac
	done
	$BB sort -u "$PENDING" > "$PENDING.tmp" 2>/dev/null && $BB mv -f "$PENDING.tmp" "$PENDING"
	say "队列现有 $(( $($BB wc -l < "$PENDING" | $BB tr -d ' ') )) 条"
}

rm_domains() {
	need_root
	local d
	for d in "$@"; do
		$BB grep -vxF "$d" "$PENDING" > "$PENDING.tmp" 2>/dev/null
		$BB mv -f "$PENDING.tmp" "$PENDING"
		# 仓库缓存里也去掉，这样下次 publish 才会真的删掉它
		if [ -s "$CACHE" ]; then
			$BB grep -v -xF "$d" "$CACHE" > "$CACHE.tmp" 2>/dev/null
			$BB mv -f "$CACHE.tmp" "$CACHE"
		fi
		# 墓碑：防止下次 sync 又把仓库里的旧内容拉回来
		echo "$d" >> "$REMOVED"
		$BB sort -u "$REMOVED" > "$REMOVED.tmp" 2>/dev/null && $BB mv -f "$REMOVED.tmp" "$REMOVED"
	done
	say "队列现有 $(( $($BB wc -l < "$PENDING" | $BB tr -d ' ') )) 条"
}

# ---------- 本地应用（写进模块规则） ----------

# 把队列写进模块的本地源段 #源(local)，并热挂生效
apply_local() {
	need_root
	local n
	n=$($BB wc -l < "$PENDING" | $BB tr -d ' ')
	[ "$n" -gt 0 ] || { say "队列是空的，没有可应用的规则"; return 1; }

	. "$MODDIR/api/common.sh"
	. "$MODDIR/api/store.sh"
	. "$MODDIR/api/host.sh"
	. "$MODDIR/api/sources.sh"

	touch "$CUSTOM_PROP" 2>/dev/null
	fix_glued_markers "$CUSTOM_PROP"
	strip_section "$CUSTOM_PROP" "#源(local)" "#END-local"
	{
		printf '#源(local)\n'
		$BB awk '{print "0.0.0.0 " $0}' "$PENDING"
		printf '#END-local\n'
	} >> "$CUSTOM_PROP"
	rebuild_and_mount >/dev/null 2>&1
	say "已把 $n 条写入模块规则段 #源(local)，并热挂生效"
	return 0
}

# 清空本地源段
clear_local() {
	need_root
	. "$MODDIR/api/common.sh"
	. "$MODDIR/api/store.sh"
	. "$MODDIR/api/host.sh"
	. "$MODDIR/api/sources.sh"
	strip_section "$CUSTOM_PROP" "#源(local)" "#END-local"
	rebuild_and_mount >/dev/null 2>&1
	say "已清空 #源(local) 段"
}

# 导出：本地缓存 + 队列 → hosts 文本
export_hosts() {
	need_root
	local all="$WORK/export_all.txt"
	: > "$all"
	if [ -s "$CACHE" ]; then
		$BB grep '^0\.0\.0\.0 ' "$CACHE" 2>/dev/null | $BB awk '{print $2}' >> "$all"
	fi
	if [ -s "$PENDING" ]; then cat "$PENDING" >> "$all"; fi
	if [ -s "$REMOVED" ]; then
		$BB grep -vxF -f "$REMOVED" "$all" > "$all.tmp" 2>/dev/null
		$BB mv -f "$all.tmp" "$all" 2>/dev/null
	fi
	$BB sort -u "$all" > "$all.tmp" 2>/dev/null && $BB mv -f "$all.tmp" "$all"
	{
		printf '!Title: GGAT Ads Rule (local export)\n'
		printf '!Update time: %s\n' "$($BB date '+%Y-%m-%d %H:%M:%S')"
		printf '!Total lines: %s\n' "$($BB wc -l < "$all" | $BB tr -d ' ')"
		printf '\n'
		$BB awk '{print "0.0.0.0 " $0}' "$all"
	}
}

# ---------- 后台采集 ----------

watch_bg() {
	need_root
	local secs="${1:-60}"
	local pidf="$WORK/watch.pid"
	if [ -f "$pidf" ]; then
		local p
		p=$($BB cat "$pidf" 2>/dev/null | $BB head -n 1 | $BB tr -d ' \r\n')
		[ -n "$p" ] && kill -0 "$p" 2>/dev/null && { say "已有采集在跑 (pid $p)"; return 1; }
	fi
	: > "$WORK/watch.log"
	# nohup + 脱离会话，避免调用方退出时把采集进程一起带走
	nohup sh "$0" watch "$secs" > "$WORK/watch.log" 2>&1 &
	_TPID=$!
	printf '%s' "$_TPID" > "$pidf"
	sleep 1
	kill -0 "$_TPID" 2>/dev/null || { say "启动失败：$(head -n 3 "$WORK/watch.log" 2>/dev/null)"; return 1; }
	say "后台采集已启动（${secs} 秒），日志：$WORK/watch.log"
}

watch_stop() {
	local pidf="$WORK/watch.pid" p=""
	[ -f "$pidf" ] && p=$($BB cat "$pidf" 2>/dev/null | $BB head -n 1 | $BB tr -d ' \r\n')
	if [ -n "$p" ]; then
		kill "$p" 2>/dev/null
		sleep 1
		kill -9 "$p" 2>/dev/null
	fi
	$BB rm -f "$pidf" 2>/dev/null
	say "已停止采集"
}

# ---------- 仓库读写 ----------

repo_file_url() { printf 'https://raw.githubusercontent.com/%s/%s/%s/%s' "$REPO_OWNER" "$REPO_NAME" "$REPO_BRANCH" "$REPO_PATH"; }

sync_repo() {
	need_root
	local url tok
	url=$(repo_file_url)
	tok=$(gh_token)
	# 优先走 GitHub API（raw 有 CDN 缓存，API 永远是最新的）
	if [ -n "$CURL" ] && [ -n "$tok" ]; then
		local api="$API/repos/$REPO_OWNER/$REPO_NAME/contents/$REPO_PATH?ref=$REPO_BRANCH"
		local b64
		b64=$($CURL -s -H "Authorization: Bearer $tok" -H "Accept: application/vnd.github+json" "$api" 2>/dev/null \
			| $BB sed -n 's/.*"content"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | $BB head -n 1 | $BB sed 's/\\n//g')
		if [ -n "$b64" ]; then
			printf '%s' "$b64" | base64 -d > "$CACHE" 2>/dev/null
		else
			$CURL -sL -o "$CACHE" "$url" 2>/dev/null
		fi
	elif command -v curl >/dev/null 2>&1; then
		curl -sL -o "$CACHE" "$url" 2>/dev/null
	else
		$BB wget -q -O "$CACHE" "$url" 2>/dev/null
	fi
	if [ -s "$CACHE" ]; then
		say "已拉取：$($BB grep -c '^0\.0\.0\.0 ' "$CACHE" 2>/dev/null) 条"
	else
		say "[提示] 拉取失败（仓库可能还没有该文件，或网络不通）"
	fi
}

publish() {
	need_root
	[ -n "$CURL" ] || die "设备上没有 curl，无法推送"
	local tok
	tok=$(gh_token)
	[ -n "$tok" ] || die "没有 GitHub token：放到 $TOKEN_FILE 或设置 GH_TOKEN"

	# 合并：仓库现有 + 待发布
	sync_repo >/dev/null 2>&1
	local all="$WORK/merge.txt"
	: > "$all"
	if [ -s "$CACHE" ]; then
		$BB grep '^0\.0\.0\.0 ' "$CACHE" 2>/dev/null | $BB awk '{print $2}' >> "$all"
	fi
	if [ -s "$PENDING" ]; then cat "$PENDING" >> "$all"; fi
	$BB sort -u "$all" > "$all.tmp" 2>/dev/null && $BB mv -f "$all.tmp" "$all"
	# 排除墓碑（已删除的域名不再被 sync 带回来）
	if [ -s "$REMOVED" ]; then
		$BB grep -vxF -f "$REMOVED" "$all" > "$all.tmp" 2>/dev/null
		$BB mv -f "$all.tmp" "$all" 2>/dev/null
	fi

	local n
	n=$($BB wc -l < "$all" | $BB tr -d ' ')
	# 仓库里原本有内容、现在清空 → 也允许发布（用于清空清单）
	if [ "$n" -eq 0 ]; then
		local have=0
		[ -s "$CACHE" ] && have=$($BB grep -c '^0\.0\.0\.0 ' "$CACHE" 2>/dev/null)
		[ "${have:-0}" -gt 0 ] || die "没有可发布的内容"
	fi

	# 生成 hosts 文本
	local body="$WORK/body.txt" b64="$WORK/body.b64"
	{
		printf '!Title: GGAT Ads Rule\n'
		printf '!Version: 1.0.0\n'
		printf '!Update time: %s\n' "$($BB date '+%Y-%m-%d %H:%M:%S')"
		printf '!Homepage: https://github.com/%s/%s\n' "$REPO_OWNER" "$REPO_NAME"
		printf '!Description: GGAT 个人广告补充清单（由采集器自动上传）\n'
		printf '!\n'
		printf '!Total lines: %s\n' "$n"
		printf '\n'
		$BB awk '{print "0.0.0.0 " $0}' "$all"
	} > "$body"

	# 取当前 sha
	local sha="" api
	api="$API/repos/$REPO_OWNER/$REPO_NAME/contents/$REPO_PATH?ref=$REPO_BRANCH"
	sha=$($CURL -s -H "Authorization: Bearer $tok" -H "Accept: application/vnd.github+json" "$api" 2>/dev/null | $BB sed -n 's/.*"sha"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | $BB head -n 1)

	base64 -w 0 "$body" > "$b64" 2>/dev/null || base64 "$body" | $BB tr -d '\n' > "$b64"
	local payload="$WORK/payload.json"
	{
		printf '{"message":"update %s (%s domains)","content":"' "GGAT-Ads-Rule" "$n"
		cat "$b64"
		printf '","branch":"%s"' "$REPO_BRANCH"
		[ -n "$sha" ] && printf ',"sha":"%s"' "$sha"
		printf '}'
	} > "$payload"

	local resp
	resp=$($CURL -s -X PUT -H "Authorization: Bearer $tok" -H "Accept: application/vnd.github+json" -H "Content-Type: application/json" \
		--data-binary "@$payload" "$api" 2>/dev/null)
	case "$resp" in
		*'"sha"'*) : ;;
		*) die "推送失败：$(printf '%s' "$resp" | head -c 200)" ;;
	esac
	: > "$PENDING"
	say "已推送 $n 条到 https://github.com/$REPO_OWNER/$REPO_NAME/$REPO_PATH"
	say "订阅地址：$(repo_file_url)"
}

status() {
	say "仓库：$REPO_OWNER/$REPO_NAME  ($REPO_BRANCH/$REPO_PATH)"
	say "订阅地址：$(repo_file_url)"
	say "本地缓存：$([ -s "$CACHE" ] && $BB grep -c '^0\.0\.0\.0 ' "$CACHE" || echo 0) 条"
	say "待发布：$($BB wc -l < "$PENDING" | $BB tr -d ' ') 条"
	say "基础源已装：$($BB awk '/^0\.0\.0\.0[[:space:]]+/ {n++} END{print n+0}' "$MODDIR/Host/all" 2>/dev/null) 条"
	say "token：$([ -n "$(gh_token)" ] && echo 已配置 || echo 未配置)"
}

auto_run() {
	local secs="${1:-60}"
	say "=== [1/3] 抓取 ${secs} 秒 ==="
	watch_dns "$secs"
	say ""
	say "=== [2/3] 候选全部入队 ==="
	add_all
	say ""
	say "=== [3/3] 上传到仓库 ==="
	publish
}

case "$1" in
	auto)       auto_run "${2:-60}" ;;
	watch)      watch_dns "${2:-60}" "${3:-}" ;;
	watch-bg)   watch_bg "${2:-60}" ;;
	stop)       watch_stop ;;
	watch-app)  watch_dns "${3:-60}" "${4:-}" ;;
	add)        shift; add_domains "$@" ;;
	add-all)    add_all ;;
	rm)         shift; rm_domains "$@" ;;
	pending)    $BB cat "$PENDING" ;;
	list)       sync_repo >/dev/null 2>&1; $BB grep '^0\.0\.0\.0 ' "$CACHE" 2>/dev/null ;;
	publish)    publish ;;
	sync)       sync_repo ;;
	apply)      apply_local ;;
	clear)      clear_local ;;
	export)     export_hosts ;;
	status)     status ;;
	*)          say "用法： auto[秒] | watch[秒][主域] | watch-bg | stop | add | add-all | rm | pending | list | apply | clear | export | publish | sync | status" ;;
esac
exit 0
