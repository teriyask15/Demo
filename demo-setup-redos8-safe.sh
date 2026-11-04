#!/usr/bin/env bash
# =============================================================================
#  demo-setup.sh — помощник настройки стенда ДЭ 09.02.06
#  «Сетевое и системное администрирование» (КИМ 2027, том 1)
#  Целевая ОС: RED OS 8 (dnf, NetworkManager/nmcli, firewalld, SELinux).
#  Запуск: sudo bash demo-setup.sh
#  Скрипт копируется на КАЖДУЮ ВМ; на каждой выбираете её пункт меню.
#  Параметры (IP, имена, пароли) хранятся в demo-setup.conf рядом со скриптом —
#  настройте один раз и копируйте conf вместе со скриптом.
#  ВНИМАНИЕ: проверяйте на тренировочном стенде. Перед экзаменом уточните,
#  разрешено ли использовать скрипты.
# =============================================================================
set -o pipefail
umask 077
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF="$SCRIPT_DIR/demo-setup-safe.conf"
case "${1:---help}" in
  --help|-h|--inspect)
    cat <<'HELP'
Безопасный режим: ничего не меняется. Для настройки только выделенной тестовой ВМ:
  sudo bash demo-setup-redos8-safe.sh --apply
В режиме --apply скрипт устанавливает пакеты, меняет сетевые и системные настройки.
Доступ по сети может пропасть, изменения не откатываются автоматически.
Сделайте снимок ВМ, работайте из консоли и подтверждайте каждый шаг.
RAID и развёртывание Samba AD отключены и выполняются вручную. Пароль может
попасть в файлы служб и аргументы процессов. Полное тестирование
на RED OS 8 ещё необходимо. Это не защищённый инструмент для рабочих серверов.
HELP
    exit 0;;
  --apply) ;;
  *) echo 'Используйте --help или --apply' >&2; exit 2;;
esac
[[ $# == 1 ]] || { echo 'Ожидается только --apply' >&2; exit 2; }
[[ $EUID -eq 0 ]] || { echo 'Для --apply необходим root (sudo).' >&2; exit 1; }
[[ -t 0 ]] || { echo 'Для --apply необходим интерактивный терминал.' >&2; exit 1; }
grep -qi 'red' /etc/os-release 2>/dev/null || { echo 'Не удалось определить RED OS. Настройка прервана.' >&2; exit 1; }
printf '%s\n' 'ТОЛЬКО ДЛЯ ВЫДЕЛЕННОЙ ТЕСТОВОЙ ВМ. Подтвердите наличие снимка и доступ к локальной консоли.'
read -r -p 'Введите LAB для продолжения: ' answer
[[ $answer == LAB ]] || { echo 'Отмена.'; exit 1; }
[[ ! -L $CONF ]] || { echo 'Конфигурация не должна быть символической ссылкой.' >&2; exit 1; }
if [[ -e $CONF ]]; then
  [[ -f $CONF && $(stat -c %u "$CONF") == 0 && $(stat -c %a "$CONF") == 600 ]] || { echo 'Файл конфигурации должен принадлежать root и иметь права 600.' >&2; exit 1; }
fi
# ------------------------- значения по умолчанию -----------------------------
DOMAIN=au-team.irpo
TZ_NAME=Asia/Yekaterinburg
PASS=''
SSH_USER=sshuser; SSH_UID=2027; SSH_PORT=2027
ADM_USER=net_admin
BANNER_TEXT='Authorized access only'
DNS_FWD=77.88.8.7; DNS_FWD2=77.88.8.3
NTP_UPSTREAM=pool.ntp.org
ROUTER_OS=linux                 # linux | ecorouter
ISO_SRC=/dev/sr0                # устройство или путь к Additional.iso
ISO_DIR=/mnt/additional
AD_WORKGROUP=AU-TEAM; AD_ADMIN=Administrator
CLI_SSH_USER=sshuser; CLI_SSH_PORT=22
# WAN
ISP_HQ_IP=172.16.1.1; HQ_RTR_WAN_IP=172.16.1.2; HQ_WAN_PFX=28
ISP_BR_IP=172.16.2.1; BR_RTR_WAN_IP=172.16.2.2; BR_WAN_PFX=28
# HQ
VLAN_SRV=100; VLAN_CLI=200; VLAN_MGMT=999
SRV_NET=192.168.100.0; SRV_PFX=27; HQ_RTR_SRV_IP=192.168.100.1; HQ_SRV_IP=192.168.100.2
CLI_NET=192.168.200.0; CLI_PFX=28; HQ_RTR_CLI_IP=192.168.200.1
DHCP_START=192.168.200.2; DHCP_END=192.168.200.14; HQ_CLI_IP=192.168.200.2; HQ_CLI_MAC=
MGMT_NET=192.168.99.0; MGMT_PFX=29; HQ_RTR_MGMT_IP=192.168.99.1; HQ_SW_MGMT_IP=192.168.99.2
# BR
FW_NET=192.168.10.0; FW_PFX=30; BR_RTR_FW_IP=192.168.10.1; BR_FW_IP=192.168.10.2
BR_NET=192.168.20.0; BR_PFX=28; BR_FW_LAN_IP=192.168.20.1; BR_SRV_IP=192.168.20.2
# GRE
GRE_IF=gre1; GRE_NET=10.10.10.0; GRE_PFX=30; HQ_GRE_IP=10.10.10.1; BR_GRE_IP=10.10.10.2
OSPF_FW_AUTH=no
# DNS: имя=IP[:ptr] через пробел (пусто = по умолчанию)
DNS_RECORDS=
WEB_DNS_IP=; DOCKER_DNS_IP=
CERT_ALG=rsa                    # rsa | gost
# интерфейсы (заполняются при запуске)
ISP_WAN_IF=; ISP_HQ_IF=; ISP_BR_IF=
HQ_RTR_WAN_IF=; HQ_RTR_LAN_IF=; BR_RTR_WAN_IF=; BR_RTR_LAN_IF=
BR_FW_WAN_IF=; BR_FW_LAN_IF=; HQ_SRV_IF=; BR_SRV_IF=; HQ_CLI_IF=
HQ_SW_UP_IF=; HQ_SW_SRV_IF=; HQ_SW_CLI_IF=

# Старая demo-setup.conf не загружается: это исполняемый код и может содержать пароль.

SETTINGS=(
"DOMAIN|Домен" "TZ_NAME|Часовой пояс" "SSH_USER|Пользователь серверов"
"SSH_UID|UID sshuser" "SSH_PORT|Порт SSH серверов" "ADM_USER|Пользователь роутеров" "BANNER_TEXT|Баннер SSH"
"DNS_FWD|DNS-форвардер 1" "DNS_FWD2|DNS-форвардер 2" "NTP_UPSTREAM|Внешний NTP для ISP (пусто = нет)"
"ROUTER_OS|ОС роутеров (linux/ecorouter)" "ISO_SRC|Additional.iso (устройство/файл)" "ISO_DIR|Точка монтирования ISO"
"AD_WORKGROUP|NetBIOS-имя домена" "AD_ADMIN|Админ домена" "CLI_SSH_USER|Пользователь HQ-CLI для Ansible" "CLI_SSH_PORT|Порт SSH HQ-CLI"
"ISP_HQ_IP|ISP: IP в сторону HQ" "HQ_RTR_WAN_IP|HQ-RTR: WAN IP" "HQ_WAN_PFX|Префикс сети ISP-HQ"
"ISP_BR_IP|ISP: IP в сторону BR" "BR_RTR_WAN_IP|BR-RTR: WAN IP" "BR_WAN_PFX|Префикс сети ISP-BR"
"VLAN_SRV|VLAN серверов" "VLAN_CLI|VLAN клиентов" "VLAN_MGMT|VLAN управления"
"SRV_NET|Сеть VLAN серверов" "SRV_PFX|Префикс" "HQ_RTR_SRV_IP|HQ-RTR в VLAN серверов" "HQ_SRV_IP|HQ-SRV IP"
"CLI_NET|Сеть VLAN клиентов" "CLI_PFX|Префикс" "HQ_RTR_CLI_IP|HQ-RTR в VLAN клиентов"
"DHCP_START|DHCP начало" "DHCP_END|DHCP конец" "HQ_CLI_IP|IP HQ-CLI (для DNS/Ansible)" "HQ_CLI_MAC|MAC HQ-CLI для резервирования (пусто=нет)"
"MGMT_NET|Сеть управления" "MGMT_PFX|Префикс" "HQ_RTR_MGMT_IP|HQ-RTR в VLAN управления" "HQ_SW_MGMT_IP|HQ-SW IP управления"
"FW_NET|Сеть BR-RTR—BR-FW" "FW_PFX|Префикс" "BR_RTR_FW_IP|BR-RTR в сторону FW" "BR_FW_IP|BR-FW в сторону RTR"
"BR_NET|Сеть BR-SRV" "BR_PFX|Префикс" "BR_FW_LAN_IP|BR-FW в сети BR-SRV" "BR_SRV_IP|BR-SRV IP"
"GRE_IF|Имя GRE-интерфейса" "GRE_NET|Сеть GRE" "GRE_PFX|Префикс GRE" "HQ_GRE_IP|HQ-RTR в туннеле" "BR_GRE_IP|BR-RTR в туннеле"
"OSPF_FW_AUTH|MD5 OSPF и на линке BR-FW (yes/no)" "DNS_RECORDS|Записи DNS имя=IP[:ptr] (пусто=по умолч.)"
"WEB_DNS_IP|IP для web (пусто=ISP_BR_IP)" "DOCKER_DNS_IP|IP для docker (пусто=ISP_HQ_IP)" "CERT_ALG|Алгоритм сертификатов (rsa/gost)"
)

# Конфигурация — только base64-значения для разрешённых ключей, без source/eval.
declare -A ALLOWED=()
for entry in "${SETTINGS[@]}"; do ALLOWED["${entry%%|*}"]=1; done
for key in ISP_WAN_IF ISP_HQ_IF ISP_BR_IF HQ_RTR_WAN_IF HQ_RTR_LAN_IF BR_RTR_WAN_IF BR_RTR_LAN_IF BR_FW_WAN_IF BR_FW_LAN_IF HQ_SRV_IF BR_SRV_IF HQ_CLI_IF HQ_SW_UP_IF HQ_SW_SRV_IF HQ_SW_CLI_IF; do ALLOWED["$key"]=1; done
if [[ -f $CONF ]]; then
  while IFS='=' read -r key encoded; do
    [[ $key =~ ^[A-Z][A-Z0-9_]*$ && -n ${ALLOWED[$key]+yes} && $encoded =~ ^[A-Za-z0-9+/]*={0,2}$ ]] || { echo 'Некорректный формат конфигурации.' >&2; exit 1; }
    value=$(printf '%s' "$encoded" | base64 -d 2>/dev/null) || { echo 'Ошибка конфигурации.' >&2; exit 1; }
    [[ $value =~ ^[A-Za-z0-9_./:@,+\ =-]*$ ]] || { echo 'Недопустимое значение конфигурации.' >&2; exit 1; }
    printf -v "$key" '%s' "$value"
  done < "$CONF"
fi
printf '%s\n' 'Введите общий пароль стенда (он не будет сохранён в файле параметров).'
read -r -s -p 'Пароль: ' PASS; echo
[[ ${#PASS} -ge 8 && ${#PASS} -le 64 && $PASS =~ ^[A-Za-z0-9@._!+-]+$ ]] || { echo 'Пароль: 8–64 символа, латинские буквы, цифры, @ . _ ! + -' >&2; exit 1; }
read -r -s -p 'Повторите пароль: ' pass2; echo
[[ $PASS == "$pass2" ]] || { echo 'Пароли не совпадают.' >&2; exit 1; }; unset pass2

# ------------------------------- утилиты -------------------------------------
C_R=$'\e[31m'; C_G=$'\e[32m'; C_Y=$'\e[33m'; C_C=$'\e[36m'; C_B=$'\e[1m'; C_0=$'\e[0m'
msg(){ echo "${C_C}==>${C_0} $*"; }
ok(){ echo "${C_G}[OK]${C_0} $*"; }
warn(){ echo "${C_Y}[!]${C_0} $*"; }
err(){ echo "${C_R}[ОШИБКА]${C_0} $*"; }
hdr(){ echo; echo "${C_B}===== $* =====${C_0}"; }
have(){ command -v "$1" >/dev/null 2>&1; }
pause(){ read -r -p "Enter — продолжить..." _; }
yesno(){ local d=${2:-y} a h; [[ $d == y ]] && h="Y/n" || h="y/N"
  read -r -p "$1 [$h]: " a || return 1; a=${a:-$d}; [[ $a =~ ^[yYдД] ]]; }
save_var(){ local v=$1 tmp
  [[ -n ${ALLOWED[$v]+yes} && $v != PASS && ! -L $CONF ]] || return 1
  tmp=$(mktemp "${CONF}.tmp.XXXXXX") || return 1
  if [[ -f $CONF ]]; then grep -v "^${v}=" "$CONF" > "$tmp" || :; fi
  printf '%s=%s\n' "$v" "$(printf '%s' "${!v}" | base64 -w 0)" >> "$tmp" || { rm -f "$tmp"; return 1; }
  chmod 600 "$tmp" && mv -f "$tmp" "$CONF"
}
ask(){ local v=$1 q=$2 a
  read -r -p "$q [${!v}]: " a || return 1
  if [[ -n $a ]]; then
    [[ $a =~ ^[A-Za-z0-9_./:@,+\ =-]*$ ]] || { err 'Недопустимые символы в параметре'; return 1; }
    printf -v "$v" '%s' "$a"
  fi
  save_var "$v"
}
ask_iface(){ local v=$1 q=$2 a
  echo "Доступные интерфейсы:"; ip -br link | grep -v '^lo ' | sed 's/^/    /'
  while :; do read -r -p "$q [${!v}]: " a || return 1; a=${a:-${!v}}
    if [[ -n $a ]] && ip link show "$a" >/dev/null 2>&1; then printf -v "$v" '%s' "$a"; save_var "$v"; return; fi
    warn "Интерфейс '$a' не найден"; done; }
backup(){ [[ -f $1 && ! -f $1.demo-bak ]] && cp -a "$1" "$1.demo-bak"; return 0; }
pkg(){ local p rc=0; dnf install -y "$@" && return 0
  for p in "$@"; do rpm -q "$p" >/dev/null 2>&1 || dnf install -y "$p" || { warn "Пакет $p не установлен"; rc=1; }; done; return $rc; }
svc_on(){ local s; for s in "$@"; do systemctl enable --now "$s" >/dev/null 2>&1 && { ok "Служба $s включена"; return 0; }; done; warn "Не удалось включить: $*"; return 1; }
pfx2mask(){ local p=$1 m="" i b; [[ $p =~ ^([0-9]|[12][0-9]|3[0-2])$ ]] || { err "Префикс должен быть от 0 до 32" >&2; return 1; }; for i in 1 2 3 4; do b=$(( p>=8 ? 8 : (p>0 ? p : 0) )); m+=$(( 256-(1<<(8-b)) )); ((i<4)) && m+=.; p=$((p-8)); done; echo "$m"; }
rev_zone(){ local IFS=.; set -- $1; echo "$3.$2.$1"; }
fqdn(){ echo "$1.$DOMAIN"; }

settings_show(){ local i=1 s v; for s in "${SETTINGS[@]}"; do v=${s%%|*}; printf '%3d) %-36s %-16s = %s\n' $i "${s#*|}" "$v" "${!v}"; i=$((i+1)); done; }
settings_menu(){ while :; do hdr "Параметры (сохраняются в $CONF)"; settings_show
  echo "  a) пройти все по очереди    0) назад"; read -r -p "Номер параметра: " n || return 1
  case $n in 0|"") return;; a|A) for s in "${SETTINGS[@]}"; do ask "${s%%|*}" "${s#*|}"; done;;
    *) [[ $n =~ ^[0-9]+$ ]] && (( n>=1 && n<=${#SETTINGS[@]} )) && { s=${SETTINGS[n-1]}; ask "${s%%|*}" "${s#*|}"; };; esac; done; }

# ------------------------------ сеть -----------------------------------------
NM_UP=()
nm_ready(){ systemctl is-active --quiet NetworkManager || { err 'NetworkManager не запущен; настройте его вручную'; return 1; }; }
nm_cleanup(){ local ifc=$1 keep=$2 u bound name ids
  ids=$(nmcli -g UUID con show) || { err "Не удалось прочитать профили NetworkManager"; return 1; }
  while IFS= read -r u; do
    [[ -n $u ]] || continue
    bound=$(nmcli -g connection.interface-name con show "$u") || return 1
    name=$(nmcli -g connection.id con show "$u") || return 1
    if [[ $bound == "$ifc" && $name != "$keep" ]]; then
      err "Профиль $name уже привязан к $ifc. Он не удалён; разберитесь вручную."; return 1
    fi
  done <<< "$ids"
}
net_eth(){ local ifc=$1 mode=$2 addr=${3-} gw=${4-} dns=${5-} c="demo-$1"
  nm_ready && nm_cleanup "$ifc" "$c" || return 1
  if nmcli -g NAME con show | grep -Fxq "$c"; then
    [[ $(nmcli -g connection.interface-name con show "$c") == "$ifc" ]] || { err "Профиль $c привязан к другому интерфейсу"; return 1; }
  else nmcli con add type ethernet ifname "$ifc" con-name "$c" >/dev/null || return 1; fi
  case $mode in
    dhcp) nmcli con mod "$c" ipv4.method auto ipv4.addresses '' ipv4.gateway '' ipv4.dns '' ipv4.ignore-auto-dns no || return 1;;
    static) nmcli con mod "$c" ipv4.method manual ipv4.addresses "$addr" ipv4.gateway "$gw" ipv4.dns "$dns" ipv4.dns-search "$DOMAIN" || return 1;;
    none) nmcli con mod "$c" ipv4.method disabled || return 1;;
    *) err 'Неизвестный режим сети'; return 1;;
  esac
  nmcli con mod "$c" ipv6.method disabled connection.autoconnect yes || return 1
  NM_UP+=("$c"); ok "$ifc: профиль $c подготовлен";
}
net_vlan(){ local p=$1 vid=$2 addr=$3 gw=${4-} dns=${5-} n="$1.$2" c="demo-$1.$2"
  nm_ready || return 1
  if nmcli -g NAME con show | grep -Fxq "$c"; then err "Профиль $c уже существует; удалите или измените вручную"; return 1; fi
  if [[ $addr == dhcp ]]; then nmcli con add type vlan con-name "$c" ifname "$n" dev "$p" id "$vid" ipv4.method auto ipv6.method disabled >/dev/null || return 1
  else nmcli con add type vlan con-name "$c" ifname "$n" dev "$p" id "$vid" ipv4.method manual ipv4.addresses "$addr" ipv4.gateway "$gw" ipv4.dns "$dns" ipv6.method disabled >/dev/null || return 1; fi
  NM_UP+=("$c"); ok "VLAN $n: профиль подготовлен";
}
net_gre(){ local l=$1 r=$2 addr=$3 n=$GRE_IF c="demo-$GRE_IF"
  nm_ready || return 1
  if nmcli -g NAME con show | grep -Fxq "$c"; then err "Профиль $c уже существует; измените вручную"; return 1; fi
  modprobe ip_gre || return 1
  nmcli con add type ip-tunnel con-name "$c" ifname "$n" mode gre local "$l" remote "$r" ip-tunnel.ttl 64 ipv4.method manual ipv4.addresses "$addr" ipv6.method disabled >/dev/null || return 1
  echo ip_gre > /etc/modules-load.d/gre.conf || return 1; NM_UP+=("$c"); ok "GRE $n: профиль подготовлен";
}
net_apply(){ local c rc=0; warn 'Применение сети может разорвать SSH; автоматического отката нет.'
  yesno 'Применить подготовленные профили?' n || return 1
  for c in "${NM_UP[@]}"; do nmcli con up "$c" >/dev/null || { err "Не удалось включить $c"; rc=1; }; done
  NM_UP=(); (( rc == 0 )) || return 1
  ip -br a; ip r
}
set_resolv(){ local c found=0 rc=0
  nm_ready || return 1
  while IFS= read -r c; do
    [[ $c == demo-* ]] || continue; found=1
    nmcli con mod "$c" ipv4.dns "$*" ipv4.ignore-auto-dns yes ipv4.dns-search "$DOMAIN" && nmcli con up "$c" >/dev/null || rc=1
  done < <(nmcli -g NAME con show --active)
  (( found && rc == 0 )) || { err 'DNS не применён: нет активного demo-профиля или возникла ошибка'; return 1; }
  ok 'DNS обновлён только на активных demo-профилях'
}
enable_forward(){ mkdir -p /etc/sysctl.d; echo 'net.ipv4.ip_forward = 1' > /etc/sysctl.d/90-demo-forward.conf
  sysctl -w net.ipv4.ip_forward=1 >/dev/null || return 1; ok "IP forwarding включён"; }
firewall_ready(){
  local status; status=$(systemctl is-active firewalld 2>/dev/null) || :
  [[ $status == inactive ]] || { err "firewalld активен или его состояние неизвестно ($status): настройте NAT/DNAT вручную; скрипт его не отключает"; return 1; }
  rpm -q iptables-services >/dev/null 2>&1 || { err 'iptables-services не установлен. Проверьте и настройте firewall вручную'; return 1; }
}
ipt_add(){ local t=$1 c=$2; shift 2; command -v iptables >/dev/null || return 1; iptables -t "$t" -C "$c" "$@" 2>/dev/null || iptables -t "$t" -A "$c" "$@"; }
ipt_save(){ firewall_ready || return 1
  local tmp; tmp=$(mktemp /etc/sysconfig/iptables.demo.XXXXXX) || return 1
  iptables-save > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" /etc/sysconfig/iptables || { rm -f "$tmp"; return 1; }
  systemctl enable iptables >/dev/null 2>&1 || return 1; ok 'Правила iptables сохранены';
}
nat_masq(){ firewall_ready || return 1; enable_forward || return 1; ipt_add nat POSTROUTING -o "$1" -j MASQUERADE || return 1; ipt_save || return 1; ok "NAT через $1"; }
dnat(){ # dnat IN_IF PORT DEST:PORT
  firewall_ready || return 1; enable_forward || return 1; ipt_add nat PREROUTING -i "$1" -p tcp --dport "$2" -j DNAT --to-destination "$3" || return 1; ok "DNAT $1:$2 -> $3"; }

# --------------------------- общие задачи ------------------------------------
c_hostname(){ local h; h=$(fqdn "$1"); hostnamectl set-hostname "$h" 2>/dev/null || hostname "$h"
  [[ -f /etc/sysconfig/network ]] && { sed -i '/^HOSTNAME=/d' /etc/sysconfig/network; echo "HOSTNAME=$h" >> /etc/sysconfig/network; }
  ok "Имя хоста: $h"; }
c_tz(){ timedatectl set-timezone "$TZ_NAME" 2>/dev/null || ln -sf "/usr/share/zoneinfo/$TZ_NAME" /etc/localtime; ok "Часовой пояс: $TZ_NAME"; date; }
sudo_nopasswd(){ local u=$1; have sudo || pkg sudo; 
  mkdir -p /etc/sudoers.d; echo "$u ALL=(ALL:ALL) NOPASSWD: ALL" > "/etc/sudoers.d/$u"; chmod 440 "/etc/sudoers.d/$u"
  grep -qE '^[#@]includedir[[:space:]]+/etc/sudoers.d' /etc/sudoers || echo '@includedir /etc/sudoers.d' >> /etc/sudoers
  visudo -c >/dev/null && ok "sudo без пароля для $u" || err "visudo -c: ошибка синтаксиса"; }
mkuser(){ local u=$1 uid=$2 p=$3
  if id "$u" >/dev/null 2>&1; then err "Пользователь $u уже существует: пароль и права не изменены"; return 1
  else useradd -m ${uid:+-u "$uid"} -s /bin/bash "$u" && ok "Создан пользователь $u ${uid:+(uid $uid)}"; fi
  echo "$u:$p" | chpasswd; getent group wheel >/dev/null && usermod -aG wheel "$u"; sudo_nopasswd "$u"; id "$u"; }
sshd_cfg(){ local c; for c in /etc/ssh/sshd_config; do [[ -f $c ]] && { echo $c; return; }; done
  pkg openssh-server >/dev/null; for c in /etc/ssh/sshd_config; do [[ -f $c ]] && { echo $c; return; }; done; }
selinux_on(){ have getenforce && [[ $(getenforce) == Enforcing ]]; }
se_port(){ # se_port ТИП ПОРТ — разрешить порт в SELinux
  selinux_on || return 0; have semanage || pkg policycoreutils-python-utils
  semanage port -a -t "$1" -p tcp "$2" 2>/dev/null || semanage port -m -t "$1" -p tcp "$2" 2>/dev/null; ok "SELinux: порт $2 -> $1"; }
os_prep(){ msg 'Подготовка RED OS 8: установка утилит';
  pkg nano vim-enhanced bind-utils tcpdump traceroute iptables-services policycoreutils-python-utils curl wget tar || return 1
  warn 'firewalld и SELinux не отключаются. Настройте необходимые разрешения вручную по правилам стенда.'
  command -v getenforce >/dev/null && getenforce; systemctl is-active firewalld || :
}
sshd_restart(){ local c=$1; [[ $SSH_PORT != 22 ]] && grep -qE "^Port $SSH_PORT" "$c" && se_port ssh_port_t "$SSH_PORT"; if sshd -t -f "$c"; then systemctl enable sshd >/dev/null 2>&1; systemctl restart sshd && ok "sshd перезапущен"; else err "Ошибка в $c (sshd -t)"; return 1; fi; }
c_sshd(){ # защищённый SSH для серверов
  local c; c=$(sshd_cfg); [[ -n $c ]] || { err "sshd_config не найден"; return 1; }; backup "$c"
  local b=${c%/*}/demo-banner; echo "$BANNER_TEXT" > "$b"
  sed -i -E '/^\s*(Port|AllowUsers|MaxAuthTries|Banner|PasswordAuthentication)\s/d;/^# demo-setup/d' "$c"
  { echo "# demo-setup"; echo "Port $SSH_PORT"; echo "AllowUsers $SSH_USER"; echo "MaxAuthTries 2"; echo "Banner $b"; echo "PasswordAuthentication yes"; cat "$c"; } > "$c.tmp" && cat "$c.tmp" > "$c" && rm -f "$c.tmp"
  sshd_restart "$c" || return 1; ss -tlnp | grep -w "$SSH_PORT" || warn "Порт SSH не обнаружен: проверьте службу"; }
c_sshd_basic(){ # просто включённый SSH с паролями (для Ansible)
  local c port=${1:-22}; c=$(sshd_cfg); [[ -n $c ]] || return 1; backup "$c"
  sed -i -E '/^\s*(PasswordAuthentication)\s/d;/^# demo-basic/d' "$c"
  grep -qE '^\s*Port\s' "$c" || [[ $port == 22 ]] || sed -i "1i Port $port" "$c"
  sed -i "1i # demo-basic\nPasswordAuthentication yes" "$c"; sshd_restart "$c"; }
chrony_conf(){ for f in /etc/chrony.conf /etc/chrony/chrony.conf; do [[ -f $f ]] && { echo $f; return; }; done; echo /etc/chrony.conf; }
chrony_client(){ local srv=$1 f; have chronyd || pkg chrony; f=$(chrony_conf); backup "$f"
  sed -i -E 's/^\s*(pool|server|peer)\s/#&/; /# demo-setup/d' "$f"; echo "server $srv iburst # demo-setup" >> "$f"
  systemctl enable chronyd >/dev/null 2>&1; systemctl restart chronyd; sleep 3; chronyc sources; ok "NTP-клиент -> $srv"; }

mount_iso(){ mountpoint -q "$ISO_DIR" && return 0; mkdir -p "$ISO_DIR"
  local s=$ISO_SRC; if [[ -f $s ]]; then mount -o loop,ro "$s" "$ISO_DIR"; else mount -o ro "$s" "$ISO_DIR" 2>/dev/null || mount -o ro /dev/cdrom "$ISO_DIR"; fi \
    && ok "ISO смонтирован в $ISO_DIR" || { err "Не удалось смонтировать $s (подключите Additional.iso или задайте ISO_SRC)"; return 1; }; }
iso_find(){ mount_iso >/dev/null || return 1; find "$ISO_DIR" -iname "$1" 2>/dev/null | head -1; }

# OSPF через FRR. frr_ospf ROUTER_ID "ifaces с md5" "активные ifaces без md5" сети...
frr_ospf(){ local rid=$1 auth=$2 plain=$3; shift 3; pkg frr || return 1
  sed -i 's/^ospfd=no/ospfd=yes/' /etc/frr/daemons; grep -q '^ospfd=yes' /etc/frr/daemons || echo ospfd=yes >> /etc/frr/daemons
  backup /etc/frr/frr.conf; local i n
  { echo "frr defaults traditional"; echo "hostname $(hostname -s)"; echo "log syslog informational"; echo "!"
    for i in $auth; do echo "interface $i"; echo " ip ospf network point-to-point"; echo " ip ospf mtu-ignore"
      echo " ip ospf authentication message-digest"; echo " ip ospf message-digest-key 1 md5 $PASS"; echo "!"; done
    echo "router ospf"; echo " ospf router-id $rid"; echo " passive-interface default"
    for i in $auth $plain; do echo " no passive-interface $i"; done
    for n in "$@"; do echo " network $n area 0"; done; echo "!"; echo "line vty"; echo "!"; } > /etc/frr/frr.conf
  chown frr:frr /etc/frr/frr.conf 2>/dev/null; systemctl enable frr >/dev/null 2>&1; systemctl restart frr
  ok "OSPF настроен (router-id $rid)"; sleep 5
  vtysh -c 'show ip ospf neighbor' 2>/dev/null; warn "Соседство появится, когда OSPF настроен на обоих концах (vtysh -c 'show ip ospf neighbor')"; }

run_menu(){ local title=$1; shift; local items=("[Подготовка] Проверить RED OS и установить утилиты|os_prep" "[M1] Изменить имя хоста|change_hostname" "$@") i ch f
  MENU_HOST=${title%% *}; MENU_HOST=${MENU_HOST,,}
  while :; do hdr "$title"; for i in "${!items[@]}"; do printf '  %2d) %s\n' $((i+1)) "${items[i]%%|*}"; done
    echo '   0) назад'; read -r -p 'Выбор одного пункта: ' ch || return 1
    [[ $ch == 0 || -z $ch ]] && return 0
    [[ $ch =~ ^[0-9]+$ ]] && (( ch>=1 && ch<=${#items[@]} )) || { warn 'Выберите один допустимый номер'; continue; }
    i=$((ch-1)); f=${items[i]#*|}; NM_UP=(); hdr "${items[i]%%|*}"
    yesno 'Выполнить этот шаг на тестовой ВМ? Он может изменить систему.' n || continue
    "$f" || warn 'Шаг завершился ошибкой. Остановитесь и проверьте состояние вручную.'
    pause || return 1
  done
}
change_hostname(){ c_hostname "$MENU_HOST"; }
router_guard(){ [[ $ROUTER_OS == ecorouter ]] && { warn "ROUTER_OS=ecorouter: этот скрипт на EcoRouter не запускается. Откройте пункт «Шпаргалка EcoRouter»."; return 1; }; return 0; }

# =============================== ISP =========================================
isp_net(){ ask_iface ISP_WAN_IF "Интерфейс ISP в Интернет (DHCP)"; ask_iface ISP_HQ_IF "Интерфейс ISP в сторону HQ-RTR"; ask_iface ISP_BR_IF "Интерфейс ISP в сторону BR-RTR"
  ask ISP_HQ_IP "IP ISP в сторону HQ"; ask HQ_WAN_PFX "Префикс"; ask ISP_BR_IP "IP ISP в сторону BR"; ask BR_WAN_PFX "Префикс"
  net_eth "$ISP_WAN_IF" dhcp || return 1; net_eth "$ISP_HQ_IF" static "$ISP_HQ_IP/$HQ_WAN_PFX" || return 1; net_eth "$ISP_BR_IF" static "$ISP_BR_IP/$BR_WAN_PFX" || return 1
  enable_forward || return 1; net_apply; }
isp_nat(){ [[ -n $ISP_WAN_IF ]] || ask_iface ISP_WAN_IF "Интерфейс ISP в Интернет"; nat_masq "$ISP_WAN_IF"; }
isp_chrony(){ have chronyd || pkg chrony; local f; f=$(chrony_conf); backup "$f"
  sed -i -E 's/^\s*(pool|server|peer|local|allow)\s/#&/; /# demo-setup/d' "$f"
  { [[ -n $NTP_UPSTREAM ]] && echo "server $NTP_UPSTREAM iburst minstratum 4 # demo-setup"
    echo "local stratum 5 # demo-setup"; echo "allow 0.0.0.0/0 # demo-setup"; } >> "$f"
  systemctl enable chronyd >/dev/null 2>&1; systemctl restart chronyd; sleep 2; chronyc tracking | grep -i stratum; ok "NTP-сервер ISP (stratum 5)"; }
NGX_CONF=
ngx_path(){ pkg nginx >/dev/null; if [[ -d /etc/nginx/sites-enabled.d ]]; then NGX_CONF=/etc/nginx/sites-enabled.d/demo-proxy.conf
  elif [[ -d /etc/nginx/conf.d ]]; then NGX_CONF=/etc/nginx/conf.d/demo-proxy.conf; else mkdir -p /etc/nginx/conf.d; NGX_CONF=/etc/nginx/conf.d/demo-proxy.conf; fi; }
ngx_loc(){ # backend auth
  echo "    location / {"; echo "        proxy_pass http://$1;"; echo "        proxy_set_header Host \$host;"
  echo "        proxy_set_header X-Real-IP \$remote_addr;"; echo "        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;"
  [[ $2 == yes ]] && { echo "        auth_basic \"Restricted\";"; echo "        auth_basic_user_file /etc/nginx/.htpasswd;"; }; echo "    }"; }
ngx_write(){ local https=$1 auth=$2 w d; w=$(fqdn web); d=$(fqdn docker); ngx_path
  { if [[ $https == yes ]]; then
      echo "server { listen 80; server_name $w $d; return 301 https://\$host\$request_uri; }"
      for n in web docker; do echo "server {"; echo "    listen 443 ssl;"; echo "    server_name $(fqdn $n);"
        echo "    ssl_certificate /etc/nginx/ssl/$n.crt;"; echo "    ssl_certificate_key /etc/nginx/ssl/$n.key;"
        if [[ $n == web ]]; then ngx_loc "$HQ_RTR_WAN_IP:8080" "$auth"; else ngx_loc "$BR_RTR_WAN_IP:8080" no; fi; echo "}"; done
    else
      echo "server {"; echo "    listen 80;"; echo "    server_name $w;"; ngx_loc "$HQ_RTR_WAN_IP:8080" "$auth"; echo "}"
      echo "server {"; echo "    listen 80;"; echo "    server_name $d;"; ngx_loc "$BR_RTR_WAN_IP:8080" no; echo "}"
    fi; } > "$NGX_CONF"
  rm -f /etc/nginx/sites-enabled.d/default.conf 2>/dev/null
  selinux_on && setsebool -P httpd_can_network_connect 1
  nginx -t && { systemctl enable nginx >/dev/null 2>&1; systemctl restart nginx; ok "nginx: $NGX_CONF"; }; }
isp_proxy(){ local a=no; yesno "Сразу включить basic-аутентификацию для web (WEB)?" y && { isp_htpasswd; a=yes; }; ngx_write no $a; }
isp_htpasswd(){ printf 'WEB:%s\n' "$(openssl passwd -apr1 "$PASS")" > /etc/nginx/.htpasswd; chmod 644 /etc/nginx/.htpasswd; ok "/etc/nginx/.htpasswd (WEB)"; }
isp_auth(){ isp_htpasswd; ngx_write "$([[ -f /etc/nginx/ssl/web.crt ]] && echo yes || echo no)" yes; }
isp_https(){ mkdir -p /etc/nginx/ssl
  msg "Копирую сертификаты с HQ-SRV (через DNAT ${HQ_RTR_WAN_IP}:$SSH_PORT, пользователь $SSH_USER)"
  scp -P "$SSH_PORT" -o StrictHostKeyChecking=no "$SSH_USER@$HQ_RTR_WAN_IP:certs/{web,docker}.{crt,key}" /etc/nginx/ssl/ \
    || { warn "Не скопировалось. Положите web.crt web.key docker.crt docker.key в /etc/nginx/ssl вручную и повторите"; return 1; }
  chmod 600 /etc/nginx/ssl/*.key || return 1; ngx_write yes "$([[ -f /etc/nginx/.htpasswd ]] && echo yes || echo no)"; }
menu_isp(){ run_menu "ISP" \
  "[М1] Сеть: WAN по DHCP, 172.16.x.x в HQ и BR|isp_net" "[М1] NAT в Интернет|isp_nat" "[М1] Часовой пояс|c_tz" \
  "[М2] NTP-сервер chrony (stratum 5)|isp_chrony" "[М3] nginx обратный прокси web/docker|isp_proxy" \
  "[М3] Basic-аутентификация WEB для web|isp_auth" "[М3] HTTPS (сертификаты с HQ-SRV)|isp_https"; }

# ============================ HQ-RTR =========================================
hqr_net(){ ask_iface HQ_RTR_WAN_IF "WAN-интерфейс (к ISP)"; ask_iface HQ_RTR_LAN_IF "LAN-интерфейс (транк к HQ-SW)"
  ask HQ_RTR_WAN_IP "WAN IP"; ask HQ_WAN_PFX "Префикс"; ask ISP_HQ_IP "Шлюз (ISP)"
  ask HQ_RTR_SRV_IP "IP в VLAN $VLAN_SRV"; ask SRV_PFX "Префикс"; ask HQ_RTR_CLI_IP "IP в VLAN $VLAN_CLI"; ask CLI_PFX "Префикс"
  ask HQ_RTR_MGMT_IP "IP в VLAN $VLAN_MGMT"; ask MGMT_PFX "Префикс"
  net_eth "$HQ_RTR_WAN_IF" static "$HQ_RTR_WAN_IP/$HQ_WAN_PFX" "$ISP_HQ_IP" "$DNS_FWD" || return 1; net_eth "$HQ_RTR_LAN_IF" none || return 1
  net_vlan "$HQ_RTR_LAN_IF" "$VLAN_SRV" "$HQ_RTR_SRV_IP/$SRV_PFX" || return 1; net_vlan "$HQ_RTR_LAN_IF" "$VLAN_CLI" "$HQ_RTR_CLI_IP/$CLI_PFX" || return 1
  net_vlan "$HQ_RTR_LAN_IF" "$VLAN_MGMT" "$HQ_RTR_MGMT_IP/$MGMT_PFX" || return 1; enable_forward || return 1; net_apply; }
hqr_user(){ mkuser "$ADM_USER" "" "$PASS"; }
hqr_gre(){ [[ -n $HQ_RTR_WAN_IF ]] || ask_iface HQ_RTR_WAN_IF "WAN-интерфейс"; net_gre "$HQ_RTR_WAN_IP" "$BR_RTR_WAN_IP" "$HQ_GRE_IP/$GRE_PFX" "$HQ_RTR_WAN_IF" || return 1; net_apply; }
hqr_ospf(){ frr_ospf "$HQ_GRE_IP" "$GRE_IF" "" "$GRE_NET/$GRE_PFX" "$SRV_NET/$SRV_PFX" "$CLI_NET/$CLI_PFX" "$MGMT_NET/$MGMT_PFX"; }
hqr_nat(){ [[ -n $HQ_RTR_WAN_IF ]] || ask_iface HQ_RTR_WAN_IF "WAN-интерфейс"; nat_masq "$HQ_RTR_WAN_IF"; }
hqr_dhcp(){ pkg dnsmasq || return 1; [[ -n $HQ_RTR_LAN_IF ]] || ask_iface HQ_RTR_LAN_IF "LAN (транк)"
  ask DHCP_START "Начало пула"; ask DHCP_END "Конец пула"; ask HQ_CLI_MAC "MAC HQ-CLI для фикс. адреса (пусто = нет)"
  backup /etc/dnsmasq.conf
  cat > /etc/dnsmasq.conf <<EOF
# demo-setup: DHCP для HQ-CLI
port=0
interface=$HQ_RTR_LAN_IF.$VLAN_CLI
dhcp-authoritative
dhcp-range=$DHCP_START,$DHCP_END,$(pfx2mask "$CLI_PFX"),12h
dhcp-option=option:router,$HQ_RTR_CLI_IP
dhcp-option=option:dns-server,$HQ_SRV_IP
dhcp-option=option:domain-name,$DOMAIN
domain=$DOMAIN
EOF
  [[ -n $HQ_CLI_MAC ]] && echo "dhcp-host=$HQ_CLI_MAC,$HQ_CLI_IP" >> /etc/dnsmasq.conf
  systemctl enable dnsmasq >/dev/null 2>&1; systemctl restart dnsmasq && ok "DHCP: $DHCP_START-$DHCP_END, gw $HQ_RTR_CLI_IP, DNS $HQ_SRV_IP"; }
hqr_dnat(){ [[ -n $HQ_RTR_WAN_IF ]] || ask_iface HQ_RTR_WAN_IF "WAN-интерфейс"
  firewall_ready || return 1; dnat "$HQ_RTR_WAN_IF" 8080 "$HQ_SRV_IP:80" || return 1; dnat "$HQ_RTR_WAN_IF" "$SSH_PORT" "$HQ_SRV_IP:$SSH_PORT" || return 1; ipt_save; }
menu_hqr(){ router_guard || return; run_menu "HQ-RTR" \
  "[М1] Сеть: WAN + VLAN $VLAN_SRV/$VLAN_CLI/$VLAN_MGMT (router-on-a-stick)|hqr_net" "[М1] Пользователь $ADM_USER (sudo без пароля)|hqr_user" \
  "[М1] GRE-туннель до BR-RTR|hqr_gre" "[М1] OSPF по туннелю (MD5)|hqr_ospf" "[М1] NAT|hqr_nat" "[М1] DHCP для HQ-CLI|hqr_dhcp" "[М1] Часовой пояс|c_tz" \
  "[М2] SSH с паролем (для Ansible)|c_sshd_basic" "[М2] NTP-клиент -> ISP|hqr_ntp" "[М2] DNAT 8080->web, $SSH_PORT->HQ-SRV|hqr_dnat"; }
hqr_ntp(){ chrony_client "$ISP_HQ_IP"; }

# ============================ BR-RTR =========================================
brr_net(){ ask_iface BR_RTR_WAN_IF "WAN-интерфейс (к ISP)"; ask_iface BR_RTR_LAN_IF "LAN-интерфейс (к BR-FW)"
  ask BR_RTR_WAN_IP "WAN IP"; ask BR_WAN_PFX "Префикс"; ask ISP_BR_IP "Шлюз (ISP)"; ask BR_RTR_FW_IP "IP в сторону BR-FW"; ask FW_PFX "Префикс"
  net_eth "$BR_RTR_WAN_IF" static "$BR_RTR_WAN_IP/$BR_WAN_PFX" "$ISP_BR_IP" "$DNS_FWD" || return 1; net_eth "$BR_RTR_LAN_IF" static "$BR_RTR_FW_IP/$FW_PFX" || return 1
  enable_forward || return 1; net_apply; }
brr_gre(){ [[ -n $BR_RTR_WAN_IF ]] || ask_iface BR_RTR_WAN_IF "WAN-интерфейс"; net_gre "$BR_RTR_WAN_IP" "$HQ_RTR_WAN_IP" "$BR_GRE_IP/$GRE_PFX" "$BR_RTR_WAN_IF" || return 1; net_apply; }
brr_ospf(){ [[ -n $BR_RTR_LAN_IF ]] || ask_iface BR_RTR_LAN_IF "LAN (к BR-FW)"; local a=$GRE_IF p=$BR_RTR_LAN_IF
  [[ $OSPF_FW_AUTH == yes ]] && { a="$GRE_IF $BR_RTR_LAN_IF"; p=""; }
  frr_ospf "$BR_GRE_IP" "$a" "$p" "$GRE_NET/$GRE_PFX" "$FW_NET/$FW_PFX"; }
brr_nat(){ [[ -n $BR_RTR_WAN_IF ]] || ask_iface BR_RTR_WAN_IF "WAN-интерфейс"; nat_masq "$BR_RTR_WAN_IF"; }
brr_dnat(){ [[ -n $BR_RTR_WAN_IF ]] || ask_iface BR_RTR_WAN_IF "WAN-интерфейс"
  firewall_ready || return 1; dnat "$BR_RTR_WAN_IF" 8080 "$BR_SRV_IP:8080" || return 1; dnat "$BR_RTR_WAN_IF" "$SSH_PORT" "$BR_SRV_IP:$SSH_PORT" || return 1; ipt_save; }
brr_ntp(){ chrony_client "$ISP_BR_IP"; }
menu_brr(){ router_guard || return; run_menu "BR-RTR" \
  "[М1] Сеть: WAN + линк к BR-FW|brr_net" "[М1] Пользователь $ADM_USER (sudo без пароля)|hqr_user" "[М1] GRE-туннель до HQ-RTR|brr_gre" \
  "[М1] OSPF (туннель MD5 + линк к BR-FW)|brr_ospf" "[М1] NAT|brr_nat" "[М1] Часовой пояс|c_tz" \
  "[М2] SSH с паролем (для Ansible)|c_sshd_basic" "[М2] NTP-клиент -> ISP|brr_ntp" "[М2] DNAT 8080->testapp, $SSH_PORT->BR-SRV|brr_dnat"; }

# ============================= BR-FW =========================================
brfw_net(){ warn "Если BR-FW — Ideco NGFW, настраивайте его через веб-интерфейс; это вариант для Linux."
  ask_iface BR_FW_WAN_IF "Интерфейс к BR-RTR"; ask_iface BR_FW_LAN_IF "Интерфейс к BR-SRV"
  ask BR_FW_IP "IP к BR-RTR"; ask FW_PFX "Префикс"; ask BR_RTR_FW_IP "Шлюз (BR-RTR)"; ask BR_FW_LAN_IP "IP в сети BR-SRV"; ask BR_PFX "Префикс"
  net_eth "$BR_FW_WAN_IF" static "$BR_FW_IP/$FW_PFX" "$BR_RTR_FW_IP" "$HQ_SRV_IP" || return 1; net_eth "$BR_FW_LAN_IF" static "$BR_FW_LAN_IP/$BR_PFX" || return 1
  enable_forward || return 1; net_apply; }
brfw_ospf(){ [[ -n $BR_FW_WAN_IF ]] || ask_iface BR_FW_WAN_IF "Интерфейс к BR-RTR"; local a="" p=$BR_FW_WAN_IF
  [[ $OSPF_FW_AUTH == yes ]] && { a=$BR_FW_WAN_IF; p=""; }; frr_ospf "$BR_FW_IP" "$a" "$p" "$FW_NET/$FW_PFX" "$BR_NET/$BR_PFX"; }
menu_brfw(){ run_menu "BR-FW (Linux-вариант)" "[М1] Сеть и маршрутизация|brfw_net" \
  "[М1] OSPF только на интерфейсе к BR-RTR|brfw_ospf" "[М1] Часовой пояс|c_tz"; }

# ============================= HQ-SW =========================================
hqsw_ovs(){ pkg openvswitch || return 1; svc_on openvswitch openvswitch-switch
  ask_iface HQ_SW_UP_IF "Аплинк к HQ-RTR (транк)"; ask_iface HQ_SW_SRV_IF "Порт к HQ-SRV"; ask_iface HQ_SW_CLI_IF "Порт к HQ-CLI"; ask HQ_SW_MGMT_IP "IP управления"
  for i in "$HQ_SW_UP_IF" "$HQ_SW_SRV_IF" "$HQ_SW_CLI_IF"; do net_eth "$i" none || return 1; done; net_apply || return 1
  ovs-vsctl --may-exist add-br hq-sw
  ovs-vsctl --may-exist add-port hq-sw "$HQ_SW_UP_IF" trunks="$VLAN_SRV,$VLAN_CLI,$VLAN_MGMT"
  ovs-vsctl --may-exist add-port hq-sw "$HQ_SW_SRV_IF" tag="$VLAN_SRV"; ovs-vsctl --may-exist add-port hq-sw "$HQ_SW_CLI_IF" tag="$VLAN_CLI"
  ovs-vsctl --may-exist add-port hq-sw mgmt tag="$VLAN_MGMT" -- set interface mgmt type=internal
  cat > /etc/systemd/system/demo-hqsw-mgmt.service <<EOF
[Unit]
Description=HQ-SW mgmt IP (demo-setup)
After=openvswitch.service network.target
[Service]
Type=oneshot
ExecStart=/bin/sh -c 'ip link set hq-sw up; ip link set mgmt up; ip addr replace $HQ_SW_MGMT_IP/$MGMT_PFX dev mgmt; ip route replace default via $HQ_RTR_MGMT_IP'
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload; systemctl enable --now demo-hqsw-mgmt >/dev/null 2>&1; ovs-vsctl show; ok "HQ-SW (Open vSwitch) настроен"; }
menu_hqsw(){ run_menu "HQ-SW (Open vSwitch)" "[М1] Коммутатор: транк + access VLAN + mgmt|hqsw_ovs" "[М1] Часовой пояс|c_tz"; }

# ============================= HQ-SRV ========================================
hqs_net(){ ask_iface HQ_SRV_IF "Интерфейс HQ-SRV"; ask HQ_SRV_IP "IP"; ask SRV_PFX "Префикс"; ask HQ_RTR_SRV_IP "Шлюз"
  if yesno "Порт приходит с тегом VLAN $VLAN_SRV (нет access-порта на коммутаторе)?" n; then
    net_eth "$HQ_SRV_IF" none || return 1; net_vlan "$HQ_SRV_IF" "$VLAN_SRV" "$HQ_SRV_IP/$SRV_PFX" "$HQ_RTR_SRV_IP" "$DNS_FWD" || return 1
  else net_eth "$HQ_SRV_IF" static "$HQ_SRV_IP/$SRV_PFX" "$HQ_RTR_SRV_IP" "$DNS_FWD" || return 1; fi; net_apply; }
srv_user(){ mkuser "$SSH_USER" "$SSH_UID" "$PASS"; }
dns_records(){ if [[ -n $DNS_RECORDS ]]; then echo "$DNS_RECORDS"; return; fi
  echo "hq-rtr=$HQ_RTR_SRV_IP:ptr br-rtr=$BR_RTR_FW_IP hq-srv=$HQ_SRV_IP:ptr hq-cli=$HQ_CLI_IP:ptr br-srv=$BR_SRV_IP:ptr docker=${DOCKER_DNS_IP:-$ISP_HQ_IP} web=${WEB_DNS_IP:-$ISP_BR_IP}"; }
hqs_dns(){ pkg dnsmasq || return 1; msg "Записи (измените в Параметрах → DNS_RECORDS при необходимости по таблице 3):"; dns_records | tr ' ' '\n'
  yesno "Продолжить с этими записями?" y || return 1; backup /etc/dnsmasq.conf; local r n ip
  { echo "# demo-setup: DNS-сервер HQ-SRV"; echo "no-resolv"; echo "no-hosts"; echo "domain-needed"; echo "bind-interfaces"
    echo "listen-address=127.0.0.1,$HQ_SRV_IP"; echo "domain=$DOMAIN"; echo "local=/$DOMAIN/"; echo "cache-size=1000"
    echo "server=$DNS_FWD"; [[ -n $DNS_FWD2 ]] && echo "server=$DNS_FWD2"
    for r in $(dns_records); do n=${r%%=*}; ip=${r#*=}
      if [[ $ip == *:ptr ]]; then echo "host-record=$(fqdn "$n"),${ip%:ptr}"; else echo "address=/$(fqdn "$n")/$ip"; fi; done
    [[ -f /etc/demo-ad-forward ]] && cat /etc/demo-ad-forward; } > /etc/dnsmasq.conf
  systemctl enable dnsmasq >/dev/null 2>&1; systemctl restart dnsmasq || { err "dnsmasq не запустился"; return 1; }
  set_resolv 127.0.0.1 || return 1
  for r in hq-srv web docker; do getent hosts "$(fqdn $r)"; done; have host && host "$HQ_SRV_IP" 127.0.0.1 | tail -1; ok "DNS настроен"; }
hqs_adfwd(){ local z; : > /etc/demo-ad-forward; for z in _msdcs _tcp _udp _sites _kerberos; do echo "server=/$z.$DOMAIN/$BR_SRV_IP" >> /etc/demo-ad-forward; done
  ok "SRV-записи AD пересылаются на BR-SRV ($BR_SRV_IP)"; DNS_RECORDS_SAVED=1; hqs_dns; }
hqs_raid(){ err 'Автоматическое создание RAID отключено: риск уничтожения дисков. Настройте вручную на выделенных дисках после проверки снимка и устройств.'; return 1; }
hqs_nfs(){ pkg nfs-utils || return 1; mountpoint -q /raid || { err "/raid не смонтирован; NFS не настраивается"; return 1; }; mkdir -p /raid/nfs; chmod 755 /raid/nfs; backup /etc/exports
  sed -i '\|^/raid/nfs|d' /etc/exports; echo "/raid/nfs $CLI_NET/$CLI_PFX(rw,sync,no_subtree_check,root_squash)" >> /etc/exports
  selinux_on && setsebool -P nfs_export_all_rw 1 2>/dev/null; svc_on nfs-server || return 1; exportfs -ra || return 1; exportfs -v; warn "root_squash включён, права записи клиентам настройте вручную по заданию"; }
hqs_ntp(){ chrony_client "$ISP_HQ_IP"; }
hqs_web(){ local src; src=$(iso_find 'index.php'); [[ -n $src ]] || { err "index.php не найден в ISO ($ISO_DIR)"; return 1; }; src=${src%/*}; msg "Файлы web: $src"; ls -l "$src"
  pkg httpd php php-mysqlnd mariadb-server mariadb || return 1
  svc_on mariadb mysqld || return 1; local sql; sql=$(find "$src" "$ISO_DIR" -maxdepth 2 -iname '*.sql' | head -1)
  mysql -u root <<EOF || return 1
CREATE DATABASE IF NOT EXISTS webdb;
CREATE USER IF NOT EXISTS 'web'@'localhost' IDENTIFIED BY '$PASS';
GRANT ALL PRIVILEGES ON webdb.* TO 'web'@'localhost';
FLUSH PRIVILEGES;
EOF
  [[ -n $sql ]] && { mysql -u root webdb < "$sql" && ok "Импортирован $sql"; } || warn "SQL-дамп не найден — импортируйте вручную"
  local root=/var/www/html; cp -f "$src"/index.php "$root"/; cp -f "$src"/logo.png "$root"/ 2>/dev/null; rm -f "$root"/index.html
  sed -i -E "s/(\\\$servername\s*=\s*)\"[^\"]*\"/\1\"localhost\"/; s/(\\\$username\s*=\s*)\"[^\"]*\"/\1\"web\"/; s/(\\\$password\s*=\s*)\"[^\"]*\"/\1\"$PASS\"/; s/(\\\$dbname\s*=\s*)\"[^\"]*\"/\1\"webdb\"/" "$root"/index.php
  warn 'Проверьте вручную параметры подключения index.php, не публикуя пароль.'
  chown -R apache:apache "$root"; selinux_on && restorecon -R "$root"; svc_on httpd; systemctl restart httpd php-fpm 2>/dev/null
  curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost/ ; }
hqs_ca(){ local D=/etc/pki/demo-ca n; mkdir -p "$D"; cd "$D" || return 1; ask CERT_ALG "Алгоритм (rsa/gost)"
  local K="-newkey rsa:2048" CK="-newkey rsa:4096" MD=-sha256
  if [[ $CERT_ALG == gost ]]; then pkg openssl-gost-engine || warn "Пакет ГОСТ-движка не найден — используйте rsa"
    K="-newkey gost2012_256 -pkeyopt paramset:A"; CK=$K; MD=-md_gost12_256
    warn "ГОСТ: nginx на ISP и браузер должны поддерживать ГОСТ-TLS. Если HTTPS не заработает — используйте rsa."; fi
  openssl req -x509 $CK -nodes $MD -days 3650 -keyout ca.key -out ca.crt -subj "/CN=AU-TEAM Root CA/O=AU-TEAM" \
    -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" || return 1
  for n in web docker; do
    openssl req $K -nodes $MD -keyout $n.key -out $n.csr -subj "/CN=$(fqdn $n)" || return 1
    printf 'subjectAltName=DNS:%s\nbasicConstraints=CA:FALSE\nkeyUsage=digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\n' "$(fqdn $n)" > $n.ext
    openssl x509 -req -in $n.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 30 $MD -extfile $n.ext -out $n.crt || return 1; done
  local H; H=$(getent passwd "$SSH_USER" | cut -d: -f6); mkdir -p "$H/certs"; cp ca.crt web.* docker.* "$H/certs/"; chown -R "$SSH_USER" "$H/certs"
  [[ -d /raid/nfs ]] && cp ca.crt /raid/nfs/ca.crt; cd - >/dev/null
  openssl x509 -in "$D/web.crt" -noout -subject -enddate; ok "CA: $D; сертификаты (30 дней) в $H/certs; ca.crt в /raid/nfs"; }
hqs_atop(){ pkg atop || return 1; local f
  for f in /etc/sysconfig/atop /etc/default/atop; do [[ -f $f ]] && { sed -i '/^LOGINTERVAL=/d' "$f"; echo "LOGINTERVAL=420" >> "$f"; }; done
  [[ -f /etc/sysconfig/atop || -f /etc/default/atop ]] || { mkdir -p /etc/sysconfig; echo "LOGINTERVAL=420" > /etc/sysconfig/atop; }
  mkdir -p /etc/systemd/system/atop.service.d; grep -q 'ExecStart=.*atop' /lib/systemd/system/atop.service 2>/dev/null && ! grep -q LOGINTERVAL /lib/systemd/system/atop.service && \
    warn "Проверьте, что atop.service использует LOGINTERVAL (systemctl cat atop)"
  svc_on atop; systemctl restart atop; ok "atop: интервал 420 с (7 мин)"; }
hqs_cups(){ pkg cups cups-pdf || return 1; svc_on cups; cupsctl --share-printers --remote-any
  local ppd; ppd=$(find /usr/share/cups /usr/share/ppd -iname '*pdf*.ppd*' 2>/dev/null | head -1)
  if [[ -n $ppd ]]; then lpadmin -p PDF -E -v cups-pdf:/ -P "$ppd"; else lpadmin -p PDF -E -v cups-pdf:/ -m "$(lpinfo -m | grep -i pdf | head -1 | cut -d' ' -f1)"; fi
  lpadmin -p PDF -o printer-is-shared=true; lpadmin -d PDF; cupsenable PDF; cupsaccept PDF; systemctl restart cups; lpstat -t | head; ok "CUPS: принтер PDF опубликован (ipp://$(fqdn hq-srv):631/printers/PDF)"; }
hqs_f2b(){ pkg fail2ban python3-systemd || return 1; warn "Проверьте конфликт fail2ban/firewalld вручную"; mkdir -p /etc/fail2ban
  cat > /etc/fail2ban/jail.local <<EOF
[DEFAULT]
bantime = 1m
findtime = 10m
maxretry = 3
banaction = iptables-multiport
[sshd]
enabled = true
port = $SSH_PORT
filter = sshd
backend = systemd
maxretry = 3
bantime = 1m
EOF
  svc_on fail2ban || return 1; systemctl restart fail2ban || return 1; sleep 2; fail2ban-client status sshd; }
hqs_backup(){ warn "Кибер Бэкап 18 ставится в основном вручную по документации."
  local f; f=$(iso_find '*yber*'); [[ -n $f ]] && msg "Найдено в ISO: $f"
  cat <<EOF
  Шаги (Задание 3):
   1. Установите сервер управления Кибер Бэкап (по заданию), создайте подразделение «irpo»
      и администратора irpoadmin с выбранным паролем.
   2. На HQ-CLI: агент + узел хранения, хранилище в каталоге /backup (пункт меню HQ-CLI).
   3. На HQ-SRV установите агент и зарегистрируйте его на сервере управления.
   4. Создайте план резервного копирования каталога /etc HQ-SRV в хранилище /backup и запустите.
EOF
  [[ -n $f ]] && yesno "Запустить найденный установщик сейчас?" n && { chmod +x "$f" 2>/dev/null; "$f"; }; return 0; }
menu_hqs(){ run_menu "HQ-SRV" \
  "[М1] Сеть|hqs_net" "[М1] Пользователь $SSH_USER (uid $SSH_UID, sudo без пароля)|srv_user" "[М1] SSH: порт $SSH_PORT, AllowUsers, баннер|c_sshd" \
  "[М1] DNS-сервер (dnsmasq, A/PTR, форвардер)|hqs_dns" "[М1] Часовой пояс|c_tz" \
  "[М2] DNS: пересылка SRV-записей AD на BR-SRV|hqs_adfwd" "[М2] RAID0 -> /raid|hqs_raid" "[М2] NFS /raid/nfs|hqs_nfs" "[М2] NTP-клиент -> ISP|hqs_ntp" \
  "[М2] Веб-приложение Apache+MariaDB|hqs_web" "[М3] Центр сертификации + сертификаты web/docker|hqs_ca" "[М3] atop (7 мин)|hqs_atop" \
  "[М3] CUPS + виртуальный PDF-принтер|hqs_cups" "[М3] fail2ban для SSH|hqs_f2b" "[М3] Кибер Бэкап (подсказки)|hqs_backup"; }

# ============================= BR-SRV ========================================
brs_net(){ ask_iface BR_SRV_IF "Интерфейс BR-SRV"; ask BR_SRV_IP "IP"; ask BR_PFX "Префикс"; ask BR_FW_LAN_IP "Шлюз (BR-FW)"
  net_eth "$BR_SRV_IF" static "$BR_SRV_IP/$BR_PFX" "$BR_FW_LAN_IP" "$HQ_SRV_IP" || return 1; net_apply; }
REALM(){ echo "${DOMAIN^^}"; }
brs_dc(){ err 'Автоматическое развёртывание/пересоздание Samba AD отключено во избежание потери существующего домена. Настройте вручную на выделенной тестовой ВМ и проверьте DNS.'; return 1; }
brs_users(){ local i u; samba-tool domain passwordsettings set --min-pwd-length=8 --account-lockout-threshold=5 --account-lockout-duration=1 --reset-account-lockout-after=1
  samba-tool group add hq 2>/dev/null; for i in 1 2 3 4 5; do u=hquser$i; samba-tool user add "$u" "$PASS" 2>/dev/null || warn "Не создан $u: возможно, уже существует; пароль не меняется"; done
  samba-tool group addmembers hq hquser1,hquser2,hquser3,hquser4,hquser5; samba-tool group listmembers hq; samba-tool domain passwordsettings show | grep -Ei 'length|lockout'; }
brs_ntp(){ chrony_client "$ISP_BR_IP"; }
brs_ansible(){ pkg ansible sshpass || pkg ansible-core sshpass || return 1; mkdir -p /etc/ansible
  local rconn="ansible_user=$ADM_USER ansible_password=$PASS ansible_port=22"
  [[ $ROUTER_OS == ecorouter ]] && rconn="ansible_user=$ADM_USER ansible_password=$PASS ansible_connection=network_cli ansible_network_os=ios"
  install -m 600 /dev/null /etc/ansible/hosts || return 1
  cat > /etc/ansible/hosts <<EOF
[servers]
hq-srv ansible_host=$HQ_SRV_IP ansible_user=$SSH_USER ansible_password=$PASS ansible_port=$SSH_PORT

[clients]
hq-cli ansible_host=$HQ_CLI_IP ansible_user=$CLI_SSH_USER ansible_password=$PASS ansible_port=$CLI_SSH_PORT

[routers]
hq-rtr ansible_host=$HQ_GRE_IP $rconn
br-rtr ansible_host=$BR_RTR_FW_IP $rconn

[all:vars]
ansible_become=yes
ansible_become_password=$PASS
EOF
  cat > /etc/ansible/ansible.cfg <<EOF
[defaults]
inventory = /etc/ansible/hosts
host_key_checking = False
interpreter_python = auto_silent
deprecation_warnings = False
EOF
  cd /etc/ansible || return 1; ansible all -m ping || { cd - >/dev/null; return 1; }; cd - >/dev/null; warn "Если HQ-CLI недоступен — проверьте его IP (HQ_CLI_IP) и SSH на HQ-CLI"; }
brs_docker(){ pkg docker-ce docker-ce-cli docker-compose-plugin || pkg docker-ce docker-compose || pkg docker docker-compose || return 1; svc_on docker || return 1
  local d; d=$(iso_find 'site_latest*'); [[ -n $d ]] || { err "Образ site_latest не найден в ISO"; return 1; }; d=${d%/*}; ls -l "$d"
  for f in "$d"/*.tar "$d"/*.tar.gz; do [[ -f $f ]] && docker load -i "$f"; done; docker images
  [[ -n $(find "$d" -iname '*readme*' | head -1) ]] && { warn "readme из ISO (сверьте переменные ниже):"; cat "$(find "$d" -iname '*readme*' | head -1)"; }
  local site db; site=$(docker images --format '{{.Repository}}:{{.Tag}}' | grep -i site | head -1); db=$(docker images --format '{{.Repository}}:{{.Tag}}' | grep -i mariadb | head -1)
  mkdir -p /root/testapp; chmod 700 /root/testapp; cat > /root/testapp/compose.yaml <<EOF
services:
  db:
    image: ${db:-mariadb:latest}
    container_name: db
    restart: always
    environment:
      MARIADB_DATABASE: testdb
      MARIADB_USER: test
      MARIADB_PASSWORD: '$PASS'
      MARIADB_ROOT_PASSWORD: '$PASS'
    volumes:
      - db_data:/var/lib/mysql
  testapp:
    image: ${site:-site:latest}
    container_name: testapp
    restart: always
    depends_on: [db]
    ports:
      - "8080:8000"
    environment:
      DB_TYPE: maria
      DB_HOST: db
      DB_NAME: testdb
      DB_USER: test
      DB_PASS: '$PASS'
      DB_PORT: 3306
volumes:
  db_data:
EOF
  warn "Проверьте /root/testapp/compose.yaml: имена БД/переменные и внутренний порт приложения (сейчас 8080:8000) — по readme/заданию."
  yesno "Отредактировать compose.yaml сейчас?" n && ${EDITOR:-vi} /root/testapp/compose.yaml
  cd /root/testapp && { docker compose up -d 2>/dev/null || docker-compose up -d; }; cd - >/dev/null; sleep 5; docker ps
  curl -s -o /dev/null -w "testapp: HTTP %{http_code}\n" http://localhost:8080/; }
brs_import(){ local s c; s=$(iso_find 'import*.sh'); c=$(iso_find 'users*.csv')
  [[ -n $c ]] || { err "users.csv не найден в ISO"; return 1; }; msg "CSV: $c"; head -3 "$c"
  if [[ -n $s ]] && yesno "Запустить внешний скрипт $s (сначала самостоятельно проверьте его содержимое)?" n; then cp "$s" "$c" /root/; cd /root && bash "./${s##*/}" "./${c##*/}"; cd - >/dev/null; return; fi
  warn "Импорт встроенным парсером: ожидается заголовок, колонки разделены ';' или ','. Укажите номера колонок."
  local lc fc pc gc; read -r -p "Колонка логина: " lc; read -r -p "Колонка имени (пусто=нет): " fc; read -r -p "Колонка пароля (пусто=общий пароль): " pc; read -r -p "Колонка группы/OU (пусто=нет): " gc
  local sep=';'; head -1 "$c" | grep -q ';' || sep=','
  tail -n +2 "$c" | tr -d '\r' | while IFS= read -r line; do [[ -z $line ]] && continue
    IFS="$sep" read -ra F <<< "$line"; local u=${F[lc-1]} p=${pc:+${F[pc-1]}}; p=${p:-$PASS}
    samba-tool user add "$u" "$p" ${fc:+--given-name="${F[fc-1]}"} >/dev/null 2>&1 && echo "+ $u" || echo "= $u (уже есть/ошибка)"
    [[ -n $gc && -n ${F[gc-1]} ]] && { samba-tool group add "${F[gc-1]}" >/dev/null 2>&1; samba-tool group addmembers "${F[gc-1]}" "$u" >/dev/null 2>&1; }
  done; ok "Импорт завершён"; }
brs_pcinfo(){ mkdir -p /etc/ansible/PC-INFO; cat > /etc/ansible/inventory.yml <<'EOF'
---
- name: Сбор информации о хостах
  hosts: hq-srv,hq-cli
  gather_facts: yes
  tasks:
    - name: Записать имя и IP в /etc/ansible/PC-INFO/<hostname>.yml
      copy:
        dest: "/etc/ansible/PC-INFO/{{ ansible_hostname }}.yml"
        content: |
          hostname: {{ ansible_hostname }}
          ip_address: {{ ansible_default_ipv4.address }}
      delegate_to: localhost
      become: no
EOF
  cd /etc/ansible && ansible-playbook /etc/ansible/inventory.yml; cd - >/dev/null; ls -l /etc/ansible/PC-INFO; cat /etc/ansible/PC-INFO/*.yml 2>/dev/null
  warn "Если в задании другой список хостов/имя плейбука — исправьте /etc/ansible/inventory.yml"; }
menu_brs(){ run_menu "BR-SRV" \
  "[М1] Сеть|brs_net" "[М1] Пользователь $SSH_USER (uid $SSH_UID, sudo без пароля)|srv_user" "[М1] SSH: порт $SSH_PORT, AllowUsers, баннер|c_sshd" "[М1] Часовой пояс|c_tz" \
  "[М2] Samba AD DC ($(REALM))|brs_dc" "[М2] Пользователи hquser1-5, группа hq, политика паролей|brs_users" "[М2] NTP-клиент -> ISP|brs_ntp" \
  "[М2] Ansible: инвентарь, ping|brs_ansible" "[М2] Docker testapp (образы из ISO)|brs_docker" \
  "[М3] Импорт пользователей из users.csv|brs_import" "[М3] Ansible-плейбук PC-INFO|brs_pcinfo"; }

# ============================= HQ-CLI ========================================
hqc_net(){ ask_iface HQ_CLI_IF "Интерфейс HQ-CLI"
  if yesno "Порт с тегом VLAN $VLAN_CLI (нет access-порта)?" n; then net_eth "$HQ_CLI_IF" none || return 1
    net_vlan "$HQ_CLI_IF" "$VLAN_CLI" dhcp || return 1
  else net_eth "$HQ_CLI_IF" dhcp || return 1; fi; net_apply || return 1; cat /etc/resolv.conf; }
hqc_join(){ pkg realmd sssd sssd-tools oddjob oddjob-mkhomedir adcli samba-common-tools krb5-workstation authselect || return 1
  getent hosts "$(fqdn br-srv)" || warn "br-srv не резолвится — проверьте DNS (DHCP должен выдавать DNS HQ-SRV)"
  host -t SRV "_ldap._tcp.$DOMAIN" || warn "SRV-записи AD не находятся — на HQ-SRV выполните «пересылка SRV-записей AD»"
  realm discover "$DOMAIN" || true
  echo "$PASS" | realm join -v -U "$AD_ADMIN" "$DOMAIN" || { err "Ввод в домен не удался (DNS, время, пароль)"; return 1; }
  sed -i 's/^use_fully_qualified_names.*/use_fully_qualified_names = False/; s|^fallback_homedir.*|fallback_homedir = /home/%u|' /etc/sssd/sssd.conf
  authselect select sssd with-mkhomedir --force; svc_on oddjobd; systemctl restart sssd
  realm list; id "hquser1" && ok "HQ-CLI в домене, пользователи видны — перезагрузите ВМ"; }
hqc_sudo(){ have sudo || pkg sudo
  printf '%%hq ALL=(ALL) %s, %s, %s\n' "$(command -v cat)" "$(command -v grep)" "$(command -v id)" > /etc/sudoers.d/hq; chmod 440 /etc/sudoers.d/hq
  grep -qE '^[#@]includedir[[:space:]]+/etc/sudoers.d' /etc/sudoers || echo '@includedir /etc/sudoers.d' >> /etc/sudoers
  visudo -c >/dev/null && ok "Группа hq: sudo только cat, grep, id"; cat /etc/sudoers.d/hq; }
hqc_nfs(){ pkg nfs-utils; mkdir -p /mnt/nfs; sed -i '\| /mnt/nfs |d' /etc/fstab
  echo "$HQ_SRV_IP:/raid/nfs /mnt/nfs nfs defaults,_netdev 0 0" >> /etc/fstab; systemctl daemon-reload; mount -a && df -h /mnt/nfs; }
hqc_ntp(){ chrony_client "$ISP_HQ_IP"; }
hqc_yandex(){ pkg yandex-browser-stable || pkg yandex-browser || warn "Пакет не найден — установите вручную"; }
hqc_ssh(){ id "$CLI_SSH_USER" >/dev/null 2>&1 || mkuser "$CLI_SSH_USER" "" "$PASS"; svc_on sshd; c_sshd_basic "$CLI_SSH_PORT"; }
hqc_ca(){ local ca=/mnt/nfs/ca.crt; [[ -f $ca ]] || { read -r -p "Путь к ca.crt (нет в /mnt/nfs): " ca; }; [[ -f $ca ]] || { err "ca.crt не найден"; return 1; }
  if [[ -d /etc/pki/ca-trust/source/anchors ]]; then cp "$ca" /etc/pki/ca-trust/source/anchors/au-team-ca.crt; update-ca-trust
  else cp "$ca" /usr/local/share/ca-certificates/au-team-ca.crt 2>/dev/null && update-ca-certificates; fi
  have certutil || pkg nss-tools; local h
  for h in /etc/skel /root /home/*; do [[ -d $h ]] || continue; mkdir -p "$h/.pki/nssdb"
    [[ -f $h/.pki/nssdb/cert9.db ]] || certutil -d "sql:$h/.pki/nssdb" -N --empty-password
    certutil -d "sql:$h/.pki/nssdb" -A -t "C,," -n "AU-TEAM CA" -i "$ca"; [[ $h == /home/* ]] && chown -R "$(stat -c %U "$h")" "$h/.pki"; done
  ok "CA добавлен в системное хранилище и NSS (браузеры)"; }
hqc_printer(){ pkg cups cups-client; svc_on cups
  lpadmin -p PDF -E -v "ipp://$(fqdn hq-srv):631/printers/PDF" -m everywhere 2>/dev/null || lpadmin -p PDF -E -v "ipp://$HQ_SRV_IP:631/printers/PDF" -m everywhere || return 1
  lpadmin -d PDF; lpoptions -d PDF; lpstat -d; ok "Принтер PDF по умолчанию"; }
hqc_backup(){ mkdir -p /backup; chmod 700 /backup; ok "Создан /backup"
  warn "Установите агент Кибер Бэкап + узел хранения на HQ-CLI, зарегистрируйте на сервере управления, хранилище — /backup."
  local f; f=$(iso_find '*yber*'); [[ -n $f ]] && { msg "Найдено: $f"; yesno "Запустить установщик?" n && { chmod +x "$f"; "$f"; }; }; return 0; }
menu_hqc(){ run_menu "HQ-CLI" \
  "[М1] Сеть: DHCP|hqc_net" "[М1] Часовой пояс|c_tz" "[М2] Ввод в домен $(REALM)|hqc_join" "[М2] sudo для группы hq (cat, grep, id)|hqc_sudo" \
  "[М2] NFS: автомонтирование /mnt/nfs|hqc_nfs" "[М2] NTP-клиент -> ISP|hqc_ntp" "[М2] Яндекс Браузер|hqc_yandex" "[М2] SSH для Ansible|hqc_ssh" \
  "[М3] Доверие к CA (HTTPS без ошибок)|hqc_ca" "[М3] Принтер PDF по умолчанию|hqc_printer" "[М3] Кибер Бэкап: /backup, агент|hqc_backup"; }

# ========================= шпаргалка EcoRouter ===============================
eco_sheet(){ local W=$C_Y; hdr "EcoRouter — шпаргалка с вашими значениями (сверяйте синтаксис с документацией!)"; cat <<EOF
${W}### HQ-RTR${C_0}
enable
configure terminal
hostname hq-rtr
ip domain-name $DOMAIN
username $ADM_USER
 password <ВВЕДИТЕ_ПАРОЛЬ>
 role admin
!
interface isp
 ip address $HQ_RTR_WAN_IP/$HQ_WAN_PFX
 ip nat outside
port te0
 service-instance te0/isp
  encapsulation untagged
  connect ip interface isp
!
interface vl$VLAN_SRV
 ip address $HQ_RTR_SRV_IP/$SRV_PFX
 ip nat inside
interface vl$VLAN_CLI
 ip address $HQ_RTR_CLI_IP/$CLI_PFX
 ip nat inside
interface vl$VLAN_MGMT
 ip address $HQ_RTR_MGMT_IP/$MGMT_PFX
 ip nat inside
port te1
 service-instance te1/vl$VLAN_SRV
  encapsulation dot1q $VLAN_SRV exact
  rewrite pop 1
  connect ip interface vl$VLAN_SRV
 service-instance te1/vl$VLAN_CLI
  encapsulation dot1q $VLAN_CLI exact
  rewrite pop 1
  connect ip interface vl$VLAN_CLI
 service-instance te1/vl$VLAN_MGMT
  encapsulation dot1q $VLAN_MGMT exact
  rewrite pop 1
  connect ip interface vl$VLAN_MGMT
!
ip route 0.0.0.0/0 $ISP_HQ_IP
interface tunnel.0
 ip address $HQ_GRE_IP/$GRE_PFX
 ip tunnel $HQ_RTR_WAN_IP $BR_RTR_WAN_IP mode gre
 ip ospf authentication message-digest
 ip ospf message-digest-key 1 md5 <ВВЕДИТЕ_ПАРОЛЬ>
!
router ospf 1
 ospf router-id $HQ_GRE_IP
 passive-interface default
 no passive-interface tunnel.0
 network $GRE_NET/$GRE_PFX area 0
 network $SRV_NET/$SRV_PFX area 0
 network $CLI_NET/$CLI_PFX area 0
 network $MGMT_NET/$MGMT_PFX area 0
!
ip nat pool HQ $SRV_NET-$HQ_RTR_MGMT_IP
ip nat source dynamic inside-to-outside pool HQ overload interface isp
ip pool CLI $DHCP_START-$DHCP_END
dhcp-server 1
 pool CLI 1
  mask $CLI_PFX
  gateway $HQ_RTR_CLI_IP
  dns $HQ_SRV_IP
  domain-name $DOMAIN
interface vl$VLAN_CLI
 dhcp-server 1
!
ip nat source static tcp $HQ_SRV_IP 80 $HQ_RTR_WAN_IP 8080
ip nat source static tcp $HQ_SRV_IP $SSH_PORT $HQ_RTR_WAN_IP $SSH_PORT
ntp server $ISP_HQ_IP
ntp timezone utc+5   ! ($TZ_NAME)
write memory

${W}### BR-RTR${C_0}
hostname br-rtr
ip domain-name $DOMAIN
username $ADM_USER / password <ВВЕДИТЕ_ПАРОЛЬ> / role admin
interface isp:  ip address $BR_RTR_WAN_IP/$BR_WAN_PFX ; ip nat outside
interface fw:   ip address $BR_RTR_FW_IP/$FW_PFX ; ip nat inside
ip route 0.0.0.0/0 $ISP_BR_IP
interface tunnel.0
 ip address $BR_GRE_IP/$GRE_PFX
 ip tunnel $BR_RTR_WAN_IP $HQ_RTR_WAN_IP mode gre
 ip ospf authentication message-digest
 ip ospf message-digest-key 1 md5 <ВВЕДИТЕ_ПАРОЛЬ>
router ospf 1
 ospf router-id $BR_GRE_IP
 passive-interface default
 no passive-interface tunnel.0
 no passive-interface fw
 network $GRE_NET/$GRE_PFX area 0
 network $FW_NET/$FW_PFX area 0
ip nat source static tcp $BR_SRV_IP 8080 $BR_RTR_WAN_IP 8080
ip nat source static tcp $BR_SRV_IP $SSH_PORT $BR_RTR_WAN_IP $SSH_PORT
ntp server $ISP_BR_IP
write memory
EOF
  pause; }

# ================================ main =======================================
main_menu(){ while :; do hdr "demo-setup (RED OS 8) — ДЭ 09.02.06 (домен $DOMAIN, хост $(hostname))"
  cat <<EOF
   1) ISP        2) HQ-RTR     3) BR-RTR     4) BR-FW
   5) HQ-SW      6) HQ-SRV     7) BR-SRV     8) HQ-CLI
   9) Шпаргалка EcoRouter
  10) Параметры (IP, имена, пароли)   11) Показать параметры
   0) Выход
EOF
  read -r -p "Какую машину настраиваем? " c || return 1
  case $c in 1) menu_isp;; 2) menu_hqr;; 3) menu_brr;; 4) menu_brfw;; 5) menu_hqsw;; 6) menu_hqs;; 7) menu_brs;; 8) menu_hqc;;
    9) eco_sheet;; 10) settings_menu;; 11) settings_show; pause;; 0) exit 0;; *) warn "Нет такого пункта";; esac; done; }

if [[ ! -s $CONF ]]; then hdr "Первый запуск"; warn "Адреса по умолчанию примерные: сверьте их с заданием."; yesno "Проверить параметры сейчас?" n && settings_menu; fi
main_menu
