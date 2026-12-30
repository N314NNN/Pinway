import Foundation
import CoreLocation

// These preferences are experimental. Never execute app-bundle scripts as root.
// The entire privileged command is constant except for finite numeric arguments.
enum MacControl {
    static let script = #"""
set -u
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
fail() { echo "$1" >&2; exit 1; }
[ "$EUID" = 0 ] || fail '需要管理员授权。'
dir=/private/var/db/pinway-location
if [ ! -e "$dir" ]; then /bin/mkdir -m 700 "$dir" || fail '创建备份目录失败。'; fi
[ -d "$dir" ] && [ ! -L "$dir" ] && [ "$(/usr/bin/stat -f '%u:%Lp' "$dir")" = 0:700 ] || fail '备份目录权限异常。'
cd "$dir" || fail '无法打开备份目录。'
uid=$(/usr/bin/id -u _locationd) || fail '未找到系统定位服务。'
domains=(com.apple.locationd com.apple.locationd.notbackedup)
keys=(SimulatedLocationLatitude SimulatedLocationLongitude SimulatedLocationAccuracy)
pref() {
    /bin/launchctl asuser "$uid" /usr/bin/sudo -n -H -u _locationd /usr/bin/defaults -currentHost "$@"
}
missing() {
    case "$1" in
        *"does not exist"*|*"Could not find key '$3' in domain"*|*"Domain '$2' not found."*) return 0 ;;
        *) return 1 ;;
    esac
}
number() { [[ "$1" =~ ^-?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?$ ]]; }
snap() {
    local d k v
    for d in "${domains[@]}"; do
        for k in "${keys[@]}"; do
            if v=$(pref read "$d" "$k" 2>diagnostic); then
                number "$v" || { echo "非数值设置 $d / $k" >&2; return 1; }
                echo "$v"
            elif missing "$(cat diagnostic)" "$d" "$k" || missing "$v" "$d" "$k"; then
                echo absent
            else
                echo "读取 $d / $k 失败" >&2
                cat diagnostic >&2
                return 1
            fi
        done
    done
}
validate() {
    local v i=0
    while IFS= read -r v; do
        [ "$v" = absent ] || number "$v" || return 1
        i=$((i+1))
    done < "$1"
    [ "$i" = 6 ]
}
apply() {
    local d k v msg
    validate "$1" || return 1
    for d in "${domains[@]}"; do
        for k in "${keys[@]}"; do
            IFS= read -r v <&3 || return 1
            if [ "$v" = absent ]; then
                msg=$(pref delete "$d" "$k" 2>&1) || missing "$msg" "$d" "$k" || { echo "$msg" >&2; return 1; }
            else
                pref write "$d" "$k" -float "$v" >/dev/null || return 1
            fi
        done
    done 3< "$1"
}
reload() {
    local old current i
    old=$(/bin/launchctl print system/com.apple.locationd | /usr/bin/awk '$1=="pid" {print $3;exit}')
    /usr/bin/killall -u root cfprefsd >/dev/null 2>&1 || :
    /bin/sleep 2
    /usr/bin/notifyutil -p com.apple.locationd/Prefs || return 1
    if /usr/bin/killall -TERM -u _locationd locationd >reload_status 2>&1; then
        for ((i=0;i<24;i++)); do
            /bin/sleep 0.25
            current=$(/bin/launchctl print system/com.apple.locationd | /usr/bin/awk '$1=="pid" {print $3;exit}')
            if [ -n "$current" ] && [ "$current" != "$old" ]; then break;fi
        done
    fi
    /usr/bin/notifyutil -p com.apple.locationd/Prefs || return 1
    /bin/sleep 1
}
verify() {
    snap >check && validate check && /usr/bin/paste "$1" check | /usr/bin/awk '
        NF!=2 {exit 1}
        $1=="absent" || $2=="absent" {if($1!=$2)exit 1;next}
        ($1-$2)>0.00002 || ($2-$1)>0.00002 {exit 1}
    '
}
trap '/bin/rm -f before desired check staged diagnostic reload_status' EXIT
if [ "$1" = reset ] && [ ! -e original ]; then echo EMPTY;exit 0;fi
snap >before && validate before || fail '读取失败，未写入。'
if [ -e original ]; then validate original || fail '原始备份不完整，已停止。';fi
if [ "$1" = set ]; then
    number "$2" && number "$3" || fail '坐标无效。'
    if [ ! -e original ]; then
        /bin/cp before staged && /bin/mv staged original || fail '无法备份，未写入。'
    fi
    printf '%s\n' "$2" "$3" 10 "$2" "$3" 10 >desired || fail '准备失败。'
elif [ "$1" = reset ]; then
    /bin/cp original desired || fail '读取备份失败。'
else
    fail '操作无效。'
fi
if apply desired && reload && verify desired; then
    if [ "$1" = reset ]; then /bin/rm -f original || fail '已恢复，备份保留。';fi
    if [ -s reload_status ]; then
        printf 'DONE %s' "$(head -c 170 reload_status)"
    else
        echo DONE
    fi
else
    if apply before && reload && verify before; then
        fail '系统未接受更改，已回退到操作前配置。原始备份已保留。'
    fi
    fail '未能确认系统定位状态。已保留原始备份，请重试「恢复 Mac」。'
fi
"""#
    static func command(_ p:Place?) throws -> String {
        var args="reset"
        if let p {
            guard p.valid else {throw Problem("Mac 坐标无效。")}
            args="set \(p.lat) \(p.lon)"
        }
        let literal="'"+script.replacingOccurrences(of:"'",with:"'\\''")+"'"
        return "/usr/bin/lockf -t 0 /private/var/db/pinway-location.lock /bin/bash -p -c "+literal+" Pinway "+args
    }
    static func run(_ point:Place?) async throws ->String {
        let cmd=try command(point)
        return try await Task.detached {
            let process=Process(),pipe=Pipe()
            process.executableURL=URL(fileURLWithPath:"/usr/bin/osascript")
            process.arguments=["-e","on run argv","-e","do shell script (item 1 of argv) with administrator privileges","-e","end run",cmd]
            process.standardOutput=pipe;process.standardError=pipe
            try process.run()
            let result=String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
            process.waitUntilExit()
            guard process.terminationStatus==0,(result=="EMPTY" || result=="DONE" || result.hasPrefix("DONE ")) else {
                if result.contains("-128") {throw Problem("已取消 Mac 授权。")}
                let detail = result.components(separatedBy:"execution error: ").last ?? result
                throw Problem(String(detail.suffix(420)))
            }
            return result
        }.value
    }
}
