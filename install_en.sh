#!/bin/sh
# Copyright (C) Juewuy

echo "***********************************************"
echo "**          欢迎使用 / Welcome to            **"
echo "**                ShellCrash                 **"
echo "**             Hardened Edition              **"
echo "***********************************************"

_def_lang_num=2
# 去原作者化：默认安装源改为本 fork 仓库（Siu-Leung/ShellCrash），不再经过上游仓库
# 安全加固：默认分支用 dev（加固版所在分支），master 是未加固的上游镜像，切勿作为默认
[ -z "$url" ] && url="https://cdn.jsdelivr.net/gh/Siu-Leung/ShellCrash@dev"

# 内置工具
cecho() {
    printf '%b\n' "$*"
}
dir_avail() {
    df -h >/dev/null 2>&1 && h="$2"
    df -P $h "${1:-.}" 2>/dev/null | awk 'NR==2 {print $4}'
}
ckcmd() {
    if command -v sh >/dev/null 2>&1; then
        command -v "$1" >/dev/null 2>&1
    else
        type "$1" >/dev/null 2>&1
    fi
}
webget() {
    # 参数【$1】代表下载目录，【$2】代表在线地址，【$3】输出显示，【$4】不启用重定向
    # 安全加固：默认开启 TLS 证书校验；仅当显式设置 SKIP_CERT=1 时才跳过证书校验
    result=""
    if curl --version >/dev/null 2>&1; then
        [ "$3" = "echooff" ] && progress='-s' || progress='-#'
        [ -z "$4" ] && redirect='-L' || redirect=''
        [ "$SKIP_CERT" = "1" ] && cert_arg='-k' || cert_arg=''
        result=$(curl -w '%{http_code}' --connect-timeout 5 $progress $redirect $cert_arg -o "$1" "$2")
        rc=$?
        if [ "$rc" = 0 ] && echo "$result" | grep -q '^2'; then
            result="200"
        else
            result=""
        fi
    elif ckcmd wget; then
        progress=''
        redirect=''
        certificate=''
        if wget --help 2>&1 | grep -q 'show-progress'; then
            [ "$3" = "echooff" ] && progress='-q' || progress='-q --show-progress'
        fi
        [ "$4" = "rediroff" ] && wget --help 2>&1 | grep -q 'max-redirect' && redirect='--max-redirect=0'
        if [ "$SKIP_CERT" = "1" ]; then
            if wget --help 2>&1 | grep -q 'no-check-certificate' || \
               ! wget --no-check-certificate --help 2>&1 | grep -qiE 'option[^a-z]*no-check-certificate'; then
                certificate='--no-check-certificate'
            fi
        fi
        [ "$3" = "echoon" ] && progress=''
        [ "$3" = "echooff" ] && progress='-q'
        wget $progress $redirect $certificate -T 5 -O "$1" "$2"
        [ $? -eq 0 ] && result="200"
    fi
}
error_down() {
    # 去原作者化：错误提示指向本 fork 仓库文档，不再引导至上游仓库
    if [ "$language" = "en" ]; then
        cecho "Please refer to \033[32mhttps://github.com/Siu-Leung/ShellCrash/blob/dev/README.md\033[0m"
        cecho "\033[33mUse an alternative source to reinstall!\033[0m"
    else
        cecho "请参考 \033[32mhttps://github.com/Siu-Leung/ShellCrash/blob/dev/README_CN.md\033[0m"
        cecho "\033[33m使用其他安装源重新安装！\033[0m"
    fi
}

# 第一步：选择安装与界面语言（支持环境变量 language=chs|en 预置跳过交互）
select_language() {
    case "$language" in
    chs | en) ;;
    *)
        echo "-----------------------------------------------"
        cecho " 1) \033[32m简体中文\033[0m"
        cecho " 2) \033[36mEnglish\033[0m"
        echo "-----------------------------------------------"
        printf '请选择语言 / Please choose language [1/2] (默认/Default: %s) > ' "$_def_lang_num"
        read -r _lang_sel
        case "$_lang_sel" in
        1) language=chs ;;
        2) language=en ;;
        *) [ "$_def_lang_num" = "2" ] && language=en || language=chs ;;
        esac
        ;;
    esac

    if [ "$language" = "en" ]; then
        I_ALIAS_TITLE="Please select an alias or enter a custom one:"
        I_EXIT_INSTALL="0 Exit Installation"
        I_ALIAS_PROMPT="Enter number or custom alias > "
        I_INSTALL_CANCEL="Installation cancelled"
        I_ALIAS_INVALID="Alias may only contain letters, digits, '_' and '-', and cannot start with a digit!"
        I_ALIAS_CONFLICT="This alias conflicts with a system command; please choose another!"
        I_DOWN_FAIL="File download failed!"
        I_EXTRACTING="Starting file extraction!"
        I_INIT_FAIL="Initialization failed, try local installation!"
        I_EXTRACT_FAIL="File extraction failed!"
        I_SEL_DIR="Please select installation directory"
        I_ENTER_NUM="Enter number > "
        I_INVALID_INPUT="Invalid input! Please try again!"
        I_XIAOMI_TITLE="Xiaomi device detected, please select installation location"
        I_XIAOMI_1_PRE="1 Install to /data, Free space: "
        I_XIAOMI_2_PRE="2 Install to /userdisk, Free space: "
        I_XIAOMI_3_PRE="3 Install to /data/other_vol, Free space: "
        I_XIAOMI_SUF=" (Supports soft-hardening)"
        I_XIAOMI_4="4 Custom directory (Not recommended for beginners!)"
        I_EXIT_SHORT="0 Exit"
        I_SEL_USB="Please select USB directory"
        I_ASUS_NO_DM="Download Master startup file not found:"
        I_ASUS_CHK=". Check settings!"
        I_ASUS_TITLE="Asus firmware detected, please select installation method"
        I_ASUS_1="1 Install via USB + Download Master (Supports all firmware, ARM only, requires USB/HDD)"
        I_ASUS_2="2 Install via auto-start script (Merlin firmware only)"
        I_ASUS_DM_TIP="Please install and enable Download Master in router WebUI first, then select the external storage directory!"
        I_ASUS_JFFS_TIP="If auto-start fails after reboot, please use USB + Download Master method instead!"
        I_CUST_SPACE="Available paths & Free space:"
        I_CUST_WARN="Path must start with /. Note: Files in virtual memory (/tmp, /opt, /sys...) will disappear after reboot!!!"
        I_CUST_PROMPT="Enter custom path > "
        I_CUST_ERR="Invalid path! Please try again!"
        I_SPACE_NOTE="Note: ShellCrash requires at least 1MB of disk space"
        I_DIR_1=" 1 Install in \033[32m/etc\033[0m (Best for root users)"
        I_DIR_2=" 2 Install in \033[32m/usr/share\033[0m (Standard Linux systems)"
        I_DIR_3=" 3 Install in \033[32mUser Directory\033[0m (Best for non-root users)"
        I_DIR_4=" 4 Install on \033[32mExternal Storage\033[0m"
        I_DIR_5=" 5 Manual path entry"
        I_NO_PERM_PRE="No write permission for "
        I_NO_PERM_SUF="! Please reset!"
        I_TARGET_PRE="Target directory: \033[32m"
        I_TARGET_MID="\033[0m | Free space: "
        I_CONFIRM_PROMPT="Confirm installation? (1/0) > "
        I_FETCHING="Retrieving installation files from server..."
        I_SUCCESS="ShellCrash installed successfully!"
        I_BASHRC_TIP="Please run [. ~/.bashrc > /dev/null] to update environment variables!"
        I_ZSHRC_TIP="Please run [. ~/.zshrc > /dev/null] to update environment variables!"
        I_MANAGE_PRE="\033[33mType \033[30;47m "
        I_MANAGE_SUF=" \033[0;33m to start management dashboard!!!\033[0m"
        I_SINGLE_ED="This hardened fork ships a single edition:"
        I_DEV_REC=" 1 \033[32mHardened build (dev, recommended)\033[0m"
        I_CUR_USER="Current User: "
        I_ROOT_WARN="Please use the root user (do not use sudo directly!) to install!"
        I_FORCE_PROMPT="Install anyway? Unknown errors may occur! (1/0) > "
        I_LATEST_VER="Latest Version: "
        I_ISSUE_TIP="\033[44mFor issues, please report at: \033[42;30m https://github.com/Siu-Leung/ShellCrash/issues \033[0m"
        I_SUP_OW="\033[37mSupports various OpenWrt-based router devices"
        I_SUP_LNX="\033[33mSupports Debian, Centos and standard Linux systems\033[0m"
        I_OLD_DIR_PRE="Old installation detected at \033[36m"
        I_OLD_DIR_SUF="\033[0m. Overwrite?"
        I_KEEP_CFG="\033[32mConfiguration files will NOT be removed during overwrite!\033[0m"
        I_OVERWRITE_1=" 1 Overwrite Installation"
        I_OVERWRITE_2=" 2 Uninstall old version and reinstall"
        I_OVERWRITE_0=" 0 Cancel"
        I_UNINSTALLED="\033[31mOld version uninstalled!\033[0m"
        I_TEST_MODE="Test Mode: Changing installation path "
        I_CANCEL_BANG="\033[31mInstallation cancelled!\033[0m"
    else
        I_ALIAS_TITLE="请选择一个别名，或使用自定义别名："
        I_EXIT_INSTALL="0 退出安装"
        I_ALIAS_PROMPT="请输入相应数字或自定义别名 > "
        I_INSTALL_CANCEL="安装已取消"
        I_ALIAS_INVALID="别名仅支持字母、数字、下划线和连字符，且不能以数字开头！"
        I_ALIAS_CONFLICT="此别名和当前系统内置命令/别名冲突，请换一个！"
        I_DOWN_FAIL="文件下载失败！"
        I_EXTRACTING="开始解压文件！"
        I_INIT_FAIL="初始化失败，请尝试本地安装！"
        I_EXTRACT_FAIL="文件解压失败！"
        I_SEL_DIR="请选择安装目录"
        I_ENTER_NUM="请输入相应数字 > "
        I_INVALID_INPUT="输入错误！请重新设置！"
        I_XIAOMI_TITLE="检测到当前设备为小米官方系统，请选择安装位置"
        I_XIAOMI_1_PRE="1 安装到 /data 目录,剩余空间："
        I_XIAOMI_2_PRE="2 安装到 /userdisk 目录,剩余空间："
        I_XIAOMI_3_PRE="3 安装到 /data/other_vol 目录,剩余空间："
        I_XIAOMI_SUF="(支持软固化功能)"
        I_XIAOMI_4="4 安装到自定义目录(不推荐，不明勿用！)"
        I_EXIT_SHORT="0 退出安装"
        I_SEL_USB="请选择U盘目录"
        I_ASUS_NO_DM="未找到下载大师自启文件："
        I_ASUS_CHK="，请检查设置！"
        I_ASUS_TITLE="检测到当前设备为华硕固件，请选择安装方式"
        I_ASUS_1="1 基于U盘+下载大师安装(支持所有固件，限ARM设备，须插入U盘或移动硬盘)"
        I_ASUS_2="2 基于自启脚本安装(仅支持部分梅林固件)"
        I_ASUS_DM_TIP="请先在路由器网页后台安装下载大师并启用，之后选择外置存储所在目录！"
        I_ASUS_JFFS_TIP="如开机无法正常自启，请重新使用U盘+下载大师安装！"
        I_CUST_SPACE="可用路径 剩余空间："
        I_CUST_WARN="路径是必须带 / 的格式，注意写入虚拟内存(/tmp,/opt,/sys...)的文件会在重启后消失！！！"
        I_CUST_PROMPT="请输入自定义路径 > "
        I_CUST_ERR="路径错误！请重新设置！"
        I_SPACE_NOTE="注意：安装ShellCrash至少需要预留约1MB的磁盘空间"
        I_DIR_1=" 1 在\033[32m/etc目录\033[0m下安装(适合root用户)"
        I_DIR_2=" 2 在\033[32m/usr/share目录\033[0m下安装(适合Linux系统)"
        I_DIR_3=" 3 在\033[32m当前用户目录\033[0m下安装(适合非root用户)"
        I_DIR_4=" 4 在\033[32m外置存储\033[0m中安装"
        I_DIR_5=" 5 手动设置安装目录"
        I_NO_PERM_PRE="没有"
        I_NO_PERM_SUF="目录写入权限！请重新设置！"
        I_TARGET_PRE="目标目录\033[32m"
        I_TARGET_MID="\033[0m空间剩余："
        I_CONFIRM_PROMPT="确认安装？(1/0) > "
        I_FETCHING="开始从服务器获取安装文件！"
        I_SUCCESS="ShellCrash 已经安装成功!"
        I_BASHRC_TIP="请执行【. ~/.bashrc > /dev/null】命令以更新环境变量！"
        I_ZSHRC_TIP="请执行【. ~/.zshrc > /dev/null】命令以更新环境变量！"
        I_MANAGE_PRE="\033[33m输入\033[30;47m "
        I_MANAGE_SUF=" \033[0;33m命令即可管理！！！\033[0m"
        I_SINGLE_ED="本加固版仅提供单一版本："
        I_DEV_REC=" 1 \033[32m加固版(dev，推荐)\033[0m"
        I_CUR_USER="当前用户:"
        I_ROOT_WARN="请尽量使用root用户（不要直接使用sudo命令！）执行安装!"
        I_FORCE_PROMPT="仍要安装？可能会产生未知错误！(1/0) > "
        I_LATEST_VER="最新版本："
        I_ISSUE_TIP="\033[44m如遇问题请到项目 Issues 反馈：\033[42;30m https://github.com/Siu-Leung/ShellCrash/issues \033[0m"
        I_SUP_OW="\033[37m支持各种基于openwrt的路由器设备"
        I_SUP_LNX="\033[33m支持Debian、Centos等标准Linux系统\033[0m"
        I_OLD_DIR_PRE="检测到旧的安装目录\033[36m"
        I_OLD_DIR_SUF="\033[0m，是否覆盖安装？"
        I_KEEP_CFG="\033[32m覆盖安装时不会移除配置文件！\033[0m"
        I_OVERWRITE_1=" 1 覆盖安装"
        I_OVERWRITE_2=" 2 卸载旧版本并安装"
        I_OVERWRITE_0=" 0 取消安装"
        I_UNINSTALLED="\033[31m 旧版本文件已卸载！\033[0m"
        I_TEST_MODE="测试模式，变更安装位置 "
        I_CANCEL_BANG="\033[31m已取消安装！\033[0m"
    fi
}

# 安装及初始化
set_alias() {
    while true; do
        echo "-----------------------------------------------"
        cecho "\033[36m$I_ALIAS_TITLE\033[0m"
        echo "-----------------------------------------------"
        cecho " 1 【\033[32mcrash\033[0m】"
        cecho " 2 【\033[32m sc \033[0m】"
        cecho " 3 【\033[32m mm \033[0m】"
        cecho " $I_EXIT_INSTALL"
        echo "-----------------------------------------------"
        read -r -p "$I_ALIAS_PROMPT" res
        case "$res" in
        0)
            echo "$I_INSTALL_CANCEL"
            exit 1
            ;;
        1)
            my_alias=crash
            ;;
        2)
            my_alias=sc
            ;;
        3)
            my_alias=mm
            ;;
        *)
            my_alias=$res
            ;;
        esac
        if ! echo "$my_alias" | grep -Eq '^[A-Za-z_][A-Za-z0-9_-]*$'; then
            cecho "\033[31m$I_ALIAS_INVALID\033[0m"
            sleep 1
            continue
        fi
        cmd=$(alias "$my_alias" 2>/dev/null | grep 'menu.sh')
        [ -z "$cmd" ] && cmd=$(command -v "$my_alias" 2>/dev/null | grep 'menu.sh')
        ckcmd "$my_alias" && [ -z "$cmd" ] && {
            cecho "\033[33m$I_ALIAS_CONFLICT\033[0m"
            sleep 1
            continue
        }
        break
    done
}
gettar() {
    tar_tmp=$(mktemp "${TMPDIR:-/tmp}/ShellCrash.tar.gz.XXXXXX" 2>/dev/null || echo "${TMPDIR:-/tmp}/ShellCrash.tar.gz.$$")
    webget "$tar_tmp" "$url/ShellCrash.tar.gz" >/dev/null 2>&1
    if [ "$result" != "200" ]; then
        rm -f "$tar_tmp"
        cecho "\033[33m$I_DOWN_FAIL\033[0m"
        error_down
        exit 1
    else
        "$CRASHDIR"/start.sh stop 2>/dev/null
        # 解压
        echo "-----------------------------------------------"
        echo "$I_EXTRACTING"
        mkdir -p "$CRASHDIR" >/dev/null
        tar -zxf "$tar_tmp" -C "$CRASHDIR"/ || tar -zxf "$tar_tmp" --no-same-owner -C "$CRASHDIR"/
        rm -f "$tar_tmp"
        if [ -s "$CRASHDIR"/init.sh ]; then
            set_alias
            . "$CRASHDIR"/init.sh >/dev/null
            [ "$?" != 0 ] && cecho "\033[33m$I_INIT_FAIL\033[0m" && exit 1
        else
            cecho "\033[33m$I_EXTRACT_FAIL\033[0m"
            error_down
            exit 1
        fi
    fi
}
set_usb_dir() {
    while true; do
        cecho "$I_SEL_DIR"
        du -hL /mnt 2>/dev/null | awk '{print " "NR" "$2"  "$1}'
        read -r -p "$I_ENTER_NUM" num
        dir=""
        if echo "$num" | grep -Eq '^[1-9][0-9]*$'; then
            dir=$(du -hL /mnt 2>/dev/null | awk '{print $2}' | sed -n "${num}p")
        fi
        if [ -z "$dir" ]; then
            cecho "\033[31m$I_INVALID_INPUT\033[0m"
            continue
        fi
        break 1
    done
}
set_xiaomi_dir() {
    cecho "\033[33m$I_XIAOMI_TITLE\033[0m"
    [ -d /data ] && cecho " ${I_XIAOMI_1_PRE}$(dir_avail /data -h)${I_XIAOMI_SUF}"
    [ -d /userdisk ] && cecho " ${I_XIAOMI_2_PRE}$(dir_avail /userdisk -h)${I_XIAOMI_SUF}"
    [ -d /data/other_vol ] && cecho " ${I_XIAOMI_3_PRE}$(dir_avail /data/other_vol -h)${I_XIAOMI_SUF}"
    cecho " $I_XIAOMI_4"
    cecho " $I_EXIT_SHORT"
    echo "-----------------------------------------------"
    read -r -p "$I_ENTER_NUM" num
    case "$num" in
    1)
        dir=/data
        ;;
    2)
        dir=/userdisk
        ;;
    3)
        dir=/data/other_vol
        ;;
    4)
        set_cust_dir
        ;;
    *)
        exit 1
        ;;
    esac
}
set_asus_usb() {
    while true; do
        cecho "$I_SEL_USB"
        du -hL /tmp/mnt 2>/dev/null | awk -F/ 'NF<=4' | awk '{print " "NR" "$2"  "$1}'
        read -r -p "$I_ENTER_NUM" num
        dir=""
        if echo "$num" | grep -Eq '^[1-9][0-9]*$'; then
            dir=$(du -hL /tmp/mnt 2>/dev/null | awk -F/ 'NF<=4' | awk '{print $2}' | sed -n "${num}p")
        fi
        if [ -z "$dir" ] || [ ! -f "$dir/asusware.arm/etc/init.d/S50downloadmaster" ]; then
            cecho "\033[31m${I_ASUS_NO_DM}$dir/asusware.arm/etc/init.d/S50downloadmaster${I_ASUS_CHK}\033[0m"
            sleep 1
        else
            break
        fi
    done
}
set_asus_dir() {
    cecho "\033[33m$I_ASUS_TITLE\033[0m"
    cecho " $I_ASUS_1"
    cecho " $I_ASUS_2"
    cecho " $I_EXIT_SHORT"
    echo "-----------------------------------------------"
    read -r -p "$I_ENTER_NUM" num
    case "$num" in
    1)
        cecho "$I_ASUS_DM_TIP"
        sleep 2
        set_asus_usb
        ;;
    2)
        cecho "$I_ASUS_JFFS_TIP"
        sleep 2
        dir=/jffs
        ;;
    *)
        exit 1
        ;;
    esac
}
set_cust_dir() {
    while true; do
        echo "-----------------------------------------------"
        echo "$I_CUST_SPACE"
        df -h | awk '{print $6,$4}' | sed 1d
        echo "$I_CUST_WARN"
        read -r -p "$I_CUST_PROMPT" dir
        if [ -z "$dir" ] || [ "$(dir_avail "$dir")" = 0 ] || echo "$dir" | grep -Eq '^/(tmp|opt|sys)(/|$)'; then
            cecho "\033[31m$I_CUST_ERR\033[0m"
            continue
        fi
        break 1
    done
}

setdir() {
    while true; do
        echo "-----------------------------------------------"
        cecho "\033[33m$I_SPACE_NOTE\033[0m"
        case "$systype" in
        Padavan) dir=/etc/storage ;;
        mi_snapshot) set_xiaomi_dir ;;
        asusrouter) set_asus_dir ;;
        ng_snapshot) dir=/tmp/mnt ;;
        *)
            cecho "$I_DIR_1"
            cecho "$I_DIR_2"
            cecho "$I_DIR_3"
            cecho "$I_DIR_4"
            cecho "$I_DIR_5"
            cecho " $I_EXIT_SHORT"
            echo "----------------------------------------------"
            read -r -p "$I_ENTER_NUM" num
            # 设置目录
            case "$num" in
            1)
                dir=/etc
                ;;
            2)
                dir=/usr/share
                ;;
            3)
                dir=~/.local/share
                mkdir -p ~/.config/systemd/user
                ;;
            4)
                set_usb_dir
                ;;
            5)
                set_cust_dir
                ;;
            *)
                echo "$I_INSTALL_CANCEL"
                exit 1
                ;;
            esac
            ;;
        esac

        if [ ! -w "$dir" ]; then
            cecho "\033[31m${I_NO_PERM_PRE}$dir${I_NO_PERM_SUF}\033[0m"
            sleep 1
        else
            cecho "${I_TARGET_PRE}$dir${I_TARGET_MID}$(dir_avail "$dir" -h)"
            read -r -p "$I_CONFIRM_PROMPT" res
            if [ "$res" = "1" ]; then
                CRASHDIR="$dir"/ShellCrash
                break
            fi
        fi
    done
}
install() {
    echo "-----------------------------------------------"
    echo "$I_FETCHING"
    echo "-----------------------------------------------"
    gettar
    echo "-----------------------------------------------"
    echo "$I_SUCCESS"
    [ "$profile" = "~/.bashrc" ] && echo "$I_BASHRC_TIP"
    [ -n "$(ls -l /bin/sh | grep -oE 'zsh')" ] && echo "$I_ZSHRC_TIP"
    echo "-----------------------------------------------"
    cecho "${I_MANAGE_PRE}$my_alias${I_MANAGE_SUF}"
    echo "-----------------------------------------------"
}
# 安全加固/去原作者化：本 fork 的加固内容只维护在 dev 分支，master/stable 是未加固的上游镜像。
# 三个选项统一落到 dev，避免用户误选到未加固版本；保留菜单项仅为兼容原交互流程。
setversion() {
    echo "-----------------------------------------------"
    cecho "\033[33m$I_SINGLE_ED\033[0m"
    cecho "$I_DEV_REC"
    echo "-----------------------------------------------"
    read -r -p "$I_ENTER_NUM" num
    release_type=dev
    url=$(echo "$url" | sed "s/@[A-Za-z0-9_.-]*/@dev/; s#/master#/dev#; s#/stable#/dev#")
}

# 安装检查
check_systype() {
    [ -f "/etc/storage/started_script.sh" ] && {
        systype=Padavan #老毛子固件
        initdir='/etc/storage/started_script.sh'
    }
    [ -d "/jffs" ] && {
        systype=asusrouter #华硕固件
        [ -f "/jffs/.asusrouter" ] && initdir='/jffs/.asusrouter'
        [ -d "/jffs/scripts" ] && initdir='/jffs/scripts/nat-start'
    }
    [ -f "/data/etc/crontabs/root" ] && systype=mi_snapshot #小米设备
    [ -w "/var/mnt/cfg/firewall" ] && systype=ng_snapshot   #NETGEAR设备
}
check_user() {
    if [ "$(id -u 2>/dev/null)" != "0" ] && [ "$USER" != "root" ] && [ -z "$systype" ]; then
        echo "${I_CUR_USER}${USER:-$(id -un 2>/dev/null)}"
        cecho "\033[31m$I_ROOT_WARN\033[0m"
        echo "-----------------------------------------------"
        read -r -p "$I_FORCE_PROMPT" res
        [ "$res" != "1" ] && exit 1
    fi
}
check_version() {
    echo "$url" | grep -Eq '(@|/)(master|stable)(/|$)' && setversion
    ver_tmp=$(mktemp "${TMPDIR:-/tmp}/sc_version.XXXXXX" 2>/dev/null || echo "${TMPDIR:-/tmp}/sc_version.$$")
    webget "$ver_tmp" "$url/version" echooff
    [ "$result" = "200" ] && versionsh=$(head -n 1 "$ver_tmp" | tr -d '\r\n ')
    rm -f "$ver_tmp"

    # 输出
    cecho "${I_LATEST_VER}\033[32m$versionsh\033[0m"
    echo "-----------------------------------------------"
    cecho "$I_ISSUE_TIP"
    cecho "$I_SUP_OW"
    cecho "$I_SUP_LNX"
}
check_dir() {
    if [ -n "$CRASHDIR" ]; then
        echo "-----------------------------------------------"
        cecho "${I_OLD_DIR_PRE}$CRASHDIR${I_OLD_DIR_SUF}"
        cecho "$I_KEEP_CFG"
        echo "$I_OVERWRITE_1"
        echo "$I_OVERWRITE_2"
        echo "$I_OVERWRITE_0"
        read -r -p "$I_ENTER_NUM" num
        case "$num" in
        1)
            install
            ;;
        2)
            [ "$CRASHDIR" != "/" ] && rm -rf "$CRASHDIR"
            echo "-----------------------------------------------"
            cecho "$I_UNINSTALLED"
            setdir
            install
            ;;
        9)
            echo "${I_TEST_MODE}$CRASHDIR"
            setdir
            install
            ;;
        *)
            cecho "$I_CANCEL_BANG"
            exit 1
            ;;
        esac
    else
        setdir
        install
    fi
}

select_language
check_systype
check_user
check_version
check_dir
