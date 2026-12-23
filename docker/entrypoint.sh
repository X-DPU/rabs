#!/bin/bash
# Container start: set up the build user, then run the command with the
# container's own environment. A build container runs `sleep infinity` here;
# build.sh runs the jobs with `docker exec`.
#
# Identity passthrough (HOST_UID != 0): the build user IS the host user --
# same name, uid, primary gid and supplementary groups (HOST_GROUPS, a list of
# gid:name) -- so every file a build writes into the workspace belongs to the
# host user exactly as if the build had run on the host, and directories that
# only one of the host user's groups may read stay readable.
# HOST_UID=0: build as root (build.sh new -r).
set -e
uid=${HOST_UID:-0}; gid=${HOST_GID:-0}; user=${HOST_USER:-user}
if [ "$uid" != 0 ]; then
    # primary group: the host's gid (named like the host group if that name is free)
    if ! getent group "$gid" >/dev/null; then
        g=$user; getent group "$g" >/dev/null && g=g$gid
        groupadd -g "$gid" "$g"
    fi
    # the user: the host's name and uid (an image account with that uid is renamed)
    old=$(getent passwd "$uid" | cut -d: -f1 || true)
    if [ -z "$old" ]; then
        getent passwd "$user" >/dev/null && user=u$uid
        useradd -u "$uid" -g "$gid" -M -d "/home/$user" -s /bin/bash "$user"
    elif [ "$old" != "$user" ] && ! getent passwd "$user" >/dev/null; then
        usermod -l "$user" -d "/home/$user" -g "$gid" "$old"
    else
        user=$old; usermod -g "$gid" "$user"
    fi
    # supplementary groups: same gids as on the host
    sup=()
    for e in ${HOST_GROUPS:-}; do
        g=${e%%:*}; n=${e#*:}
        [[ $g =~ ^[0-9]+$ ]] && [ "$g" != "$gid" ] && [ "$g" != 0 ] || continue
        if ! getent group "$g" >/dev/null; then
            getent group "$n" >/dev/null && n=g$g
            groupadd -g "$g" "$n"
        fi
        sup+=("$(getent group "$g" | cut -d: -f1)")
    done
    if [ ${#sup[@]} -gt 0 ]; then usermod -G "$(IFS=,; echo "${sup[*]}")" "$user"; fi
fi
user=$(getent passwd "$uid" | cut -d: -f1)
home=$(getent passwd "$uid" | cut -d: -f6)
mkdir -p "$home"; chown "$uid:$gid" "$home"
export HOME=$home USER=$user LOGNAME=$user
touch /run/buildenv.ready

[ $# -gt 0 ] || set -- bash
if [ "$1" = bash ] && [ $# -eq 1 ]; then
    exec gosu "$user" bash --rcfile /opt/buildenv/shellrc -i
fi
exec gosu "$user" bash -c 'source /opt/buildenv/env.sh; exec "$@"' buildenv "$@"
