## Test of go-scheduler argument handling

#
# Variable initialization
#
source /etc/proxysql-admin.cnf
PXC_BASEDIR=$WORKDIR/pxc-bin
PROXYSQL_BASEDIR=$WORKDIR/proxysql-bin

@test "run percona-scheduler-admin under root privileges" {
    if [[ $(id -u) -ne 0 ]] ; then
        skip "Skipping this test, because you are NOT running under root"
    fi
    run $WORKDIR/percona-scheduler-admin
    echo "$output" >&2
    [ "$status" -eq  1 ]
    [ "${lines[0]}" = "Usage: percona-scheduler-admin [ options ]" ]
}

@test "run percona-scheduler-admin without any arguments" {
    run sudo $WORKDIR/percona-scheduler-admin
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [ "${lines[0]}" = "Usage: percona-scheduler-admin [ options ]" ]
}

@test "run percona-scheduler-admin --help" {
    run sudo $WORKDIR/percona-scheduler-admin --help
    echo "$output" >&2
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "Usage: percona-scheduler-admin [ options ]" ]
}

@test "run percona-scheduler-admin with wrong option" {
    run sudo $WORKDIR/percona-scheduler-admin test
    echo "$output" >&2
    [ "$status" -eq 2 ]
}

@test "run percona-scheduler-admin --config-file without parameters" {
    run sudo $WORKDIR/percona-scheduler-admin --config-file
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run percona-scheduler-admin --config-file with incorrect filename" {
    run sudo $WORKDIR/percona-scheduler-admin --config-file=$SCRIPTDIR/missing_file.txt
    echo "$output" >&2
    [ "$status" -eq 2 ]
}

@test "run percona-scheduler-admin --proxysql-username without parameters" {
    run sudo $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --proxysql-username
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run percona-scheduler-admin --proxysql-port without parameters" {
    run sudo $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --proxysql-port
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run percona-scheduler-admin --proxysql-hostname without parameters" {
    run sudo $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --proxysql-hostname
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run percona-scheduler-admin --cluster-username without parameters" {
    run sudo $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --cluster-username
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run percona-scheduler-admin --cluster-port without parameters" {
    run sudo $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --cluster-port
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run percona-scheduler-admin --cluster-hostname without parameters" {
    run sudo $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --cluster-hostname
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run percona-scheduler-admin --cluster-app-username without parameters" {
    run sudo $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --cluster-app-username
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run percona-scheduler-admin --monitor-username without parameters" {
    run sudo $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --monitor-username
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run percona-scheduler-admin --write-node without parameters" {
    run sudo $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --write-node
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ .*--write-node.* ]]
}

@test "run percona-scheduler-admin --write-node with missing port" {
    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --write-node=1.1.1.1,2.2.2.2:44 --disable
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*--write-node.*expects.* ]]

    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --write-node=[1:1:1:1],[2:2:2:2]:44 --disable
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*--write-node.*expects.* ]]
}

@test "run percona-scheduler-admin --include-users and --exclude-users without parameters" {
    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --syncusers --include-users
    echo "$output" >&2
    [ "$status" -eq 1 ]

    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --syncusers --exclude-users
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run percona-scheduler-admin --include-users and --exclude-users with a missing file" {
    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --syncusers --include-users=/dummy/file/should/not/exist.list
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "$output" =~ ERROR.*Could.not.find.the.user.filter.file.*--include-users ]]

    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --sync-multi-cluster-users --exclude-users=/tmp
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "$output" =~ ERROR.*Could.not.find.the.user.filter.file.*--exclude-users ]]
}

@test "run percona-scheduler-admin --include-users and --exclude-users with unsupported commands" {
    # Any existing file will do: the option check comes first
    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --include-users=$WORKDIR/testsuite.toml --update-cluster
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "$output" =~ ERROR.*--include-users.and.--exclude-users.options.can.only.be.used ]]

    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --exclude-users=$WORKDIR/testsuite.toml --disable
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "$output" =~ ERROR.*--include-users.and.--exclude-users.options.can.only.be.used ]]
}

@test "run percona-scheduler-admin with a missing user filter file in the config file" {
    local config_dir config_file
    config_dir=$(mktemp -d)
    config_file="$config_dir/testsuite.toml"
    sudo cp $WORKDIR/testsuite.toml "$config_file"
    sudo sed -i "s|^\[setup\][ \t]*$|[setup]\nsyncUsersIncludeFile=\"/dummy/file/should/not/exist.list\"|" "$config_file"

    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file="$config_file" --syncusers
    echo "$output" >&2
    sudo rm -rf "$config_dir"
    [ "$status" -eq 1 ]
    [[ "$output" =~ ERROR.*Could.not.find.the.user.filter.file.*syncUsersIncludeFile ]]
}

@test "run percona-scheduler-admin --version check" {
    admin_version=$(sudo $WORKDIR/percona-scheduler-admin -v | head -1 | grep --extended-regexp -oe '[1-9]\.[0-9]\.[0-9]+')
    scheduler_version=$(sudo $WORKDIR/percona-scheduler-admin -v | head -1 | grep --extended-regexp -oe '[1-9]\.[0-9]\.[0-9]+')
    proxysql_version=$(sudo $PROXYSQL_BASEDIR/usr/bin/proxysql --help | grep --extended-regexp -oe '[1-9]\.[0-9]\.[0-9]+')
    echo "proxysql_version:$proxysql_version  admin_version:$admin_version  scheduler_version:$scheduler_version" >&2

    # All the versions should be the same
    [ "${proxysql_version}" = "${admin_version}" ]
    [ "${admin_version}" = "${scheduler_version}" ]
}

# Mutually exclusive options
@test "run percona-scheduler-admin --auto-assign-weights, write-node and --update-write-weight options" {
    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --auto-assign-weights --write-node=1.1.1.1,2.2.2.2:44
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*options.are.mutually.exclusive.* ]]

    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --write-node=2.2.2.2:44 --update-write-weight="[::1]:4130,2000"
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*options.are.mutually.exclusive.* ]]

    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --update-write-weight="[::1]:4130,2000" --auto-assign-weights
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*options.are.mutually.exclusive.* ]]
}

# Malformed address in --update-write-weight
@test "run percona-scheduler-admin --update-write-weight" {
    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --update-write-weight="[::1]:4130av,20s00"
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*expected.address.in.format.* ]]

    run sudo PATH=$PATH $WORKDIR/percona-scheduler-admin --config-file=$WORKDIR/testsuite.toml --update-write-weight="[::1]:4130,20s00"
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*Weight.in.--update-write-weight.requires.a.number.* ]]
}
