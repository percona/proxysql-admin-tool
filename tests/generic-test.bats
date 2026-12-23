## Generic bats tests

#
# Variable initialization
#
source /etc/proxysql-admin.cnf
PXC_BASEDIR=$WORKDIR/pxc-bin
PROXYSQL_BASEDIR=$WORKDIR/proxysql-bin

@test "run proxysql-admin under root privileges" {
    if [[ $(id -u) -ne 0 ]] ; then
        skip "Skipping this test, because you are NOT running under root"
    fi
    run $WORKDIR/proxysql-admin
    echo "$output" >&2
    [ "$status" -eq  1 ]
    [ "${lines[0]}" = "Usage: proxysql-admin [ options ]" ]
}

@test "run proxysql-admin without any arguments" {
    run sudo $WORKDIR/proxysql-admin
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [ "${lines[0]}" = "Usage: proxysql-admin [ options ]" ]
}

@test "run proxysql-admin --help" {
    run sudo $WORKDIR/proxysql-admin --help
    echo "$output" >&2
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "Usage: proxysql-admin [ options ]" ]
}

@test "run proxysql-admin with wrong option" {
    run sudo $WORKDIR/proxysql-admin test
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run proxysql-admin --config-file without parameters" {
    run sudo $WORKDIR/proxysql-admin --config-file
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run proxysql-admin check default configuration file" {
    run ls /etc/proxysql-admin.cnf 
    echo "$output" >&2
    [ "$status" -eq 0 ]
	[ "${lines[0]}" == "/etc/proxysql-admin.cnf" ]
}

@test "run proxysql-admin --proxysql-username without parameters" {
    run sudo $WORKDIR/proxysql-admin --proxysql-username
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run proxysql-admin --proxysql-port without parameters" {
    run sudo $WORKDIR/proxysql-admin --proxysql-port
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run proxysql-admin --proxysql-hostname without parameters" {
    run sudo $WORKDIR/proxysql-admin --proxysql-hostname
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run proxysql-admin --cluster-username without parameters" {
    run sudo $WORKDIR/proxysql-admin --cluster-username
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run proxysql-admin --cluster-port without parameters" {
    run sudo $WORKDIR/proxysql-admin --cluster-port
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run proxysql-admin --cluster-hostname without parameters" {
    run sudo $WORKDIR/proxysql-admin --cluster-hostname
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run proxysql-admin --cluster-app-username without parameters" {
    run sudo $WORKDIR/proxysql-admin --cluster-app-username
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run proxysql-admin --monitor-username without parameters" {
    run sudo $WORKDIR/proxysql-admin --monitor-username
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run proxysql-admin --mode without parameters" {
    run sudo $WORKDIR/proxysql-admin --mode
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run proxysql-admin --mode check wrong option" {
    run sudo $WORKDIR/proxysql-admin --mode=foo
    echo "$output" >&2
    [ "$status" -eq 1 ]
	[ "${lines[0]}" == "ERROR : Invalid --mode passed: 'foo'" ]
}

@test "run proxysql-admin --write-node without parameters" {
    run sudo $WORKDIR/proxysql-admin --write-node
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ .*--write-node.* ]]
}

@test "run proxysql-admin --write-node with missing port" {
    run sudo $WORKDIR/proxysql-admin --write-node=1.1.1.1,2.2.2.2:44 --disable
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*--write-node.*expects.* ]]

    run sudo $WORKDIR/proxysql-admin --write-node=[1:1:1:1],[2:2:2:2]:44 --disable
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*--write-node.*expects.* ]]
}

@test "run proxysql-admin --server without parameters" {
    run sudo $WORKDIR/proxysql-admin --server
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ .*--server.* ]]
}

@test "run proxysql-admin --server with missing port" {
    run sudo $WORKDIR/proxysql-admin --server=1.1.1.1 --syncusers
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*--server.*expected.* ]]

    run sudo $WORKDIR/proxysql-admin --server=[1:1:1:1] --syncusers
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*--server.*expected.* ]]
}

@test "run proxysql-admin --server with unsupported commands" {
    run sudo $WORKDIR/proxysql-admin --server=1.1.1.1 --disable
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*--server.*can.only.be.used.* ]]

    run sudo $WORKDIR/proxysql-admin --server=[1:1:1:1] --update-cluster
    echo "$output" >&2
    [ "$status" -eq 1 ]
    [[ "${lines[0]}" =~ ERROR.*--server.*can.only.be.used.* ]]
}

@test 'run proxysql-admin --max-connections with empty parameters' {
    run sudo $WORKDIR/proxysql-admin --max-connections
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test 'run proxysql-admin --max-connections without parameters' {
    run sudo $WORKDIR/proxysql-admin --max-connections=
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test 'run proxysql-admin --max-connections with non-number parameter' {
    run sudo $WORKDIR/proxysql-admin --max-connections=abc
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test 'run proxysql-admin --max-connections with negative values' {
    run sudo $WORKDIR/proxysql-admin --max-connections=-1
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test 'run proxysql-admin --login-file with nonexistent file' {
    run sudo $WORKDIR/proxysql-admin --login-file=dummy.file.should.not.exist.cnf
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test 'run proxysql-admin --login-file with nonexistent --login-password-file' {
    run sudo $WORKDIR/proxysql-admin --login-file=login-file.cnf --login-password-file=dummy.file.should.not.exist.cnf
    echo "$output" >&2
    [ "$status" -eq 1 ]
}

@test "run proxysql-admin --version check" {
    admin_version=$(sudo $WORKDIR/proxysql-admin -v | grep --extended-regexp -oe '[1-9]\.[0-9]\.[0-9]+')
    proxysql_version=$(sudo $PROXYSQL_BASEDIR/usr/bin/proxysql --help | grep --extended-regexp -oe '[1-9]\.[0-9]\.[0-9]+')
    echo "proxysql_version:$proxysql_version  admin_version:$admin_version" >&2
    [ "${proxysql_version}" = "${admin_version}" ]
}

@test "run proxysql-admin with an invalid --cluster-ssl-mode or --proxysql-ssl-mode" {
    # Any readable file passes the CA file check (the mode is checked first)
    run sudo $WORKDIR/proxysql-admin --is-enabled --cluster-ssl-mode=REQUIRED --cluster-ssl-ca=/etc/proxysql-admin.cnf
    echo "$output" >&2
    # REQUIRED does not verify the certificate, so it is refused
    [ "$status" -eq 1 ]
    # The error names the option and the value
    [[ "${lines[0]}" =~ ERROR.*Invalid.--cluster-ssl-mode.*REQUIRED ]]

    run sudo $WORKDIR/proxysql-admin --is-enabled --proxysql-ssl-mode=PREFERRED --proxysql-ssl-ca=/etc/proxysql-admin.cnf
    echo "$output" >&2
    # PREFERRED does not verify the certificate, so it is refused
    [ "$status" -eq 1 ]
    # The error names the option and the value
    [[ "${lines[0]}" =~ ERROR.*Invalid.--proxysql-ssl-mode.*PREFERRED ]]
}

@test "run proxysql-admin and proxysql-status with an empty --*-ssl-mode or --*-ssl-ca" {
    local option
    for option in --cluster-ssl-mode --cluster-ssl-ca --proxysql-ssl-mode --proxysql-ssl-ca; do
        run sudo $WORKDIR/proxysql-admin --is-enabled "${option}="
        echo "$output" >&2
        # An empty value is refused (it must not clear the config file value)
        [ "$status" -eq 1 ]
        # The error names the option
        [[ "${lines[0]}" =~ ERROR.*The.${option}.option.cannot.be.empty ]]
    done

    for option in --proxysql-ssl-mode --proxysql-ssl-ca; do
        run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-status --main "${option}="
        echo "$output" >&2
        # proxysql-status refuses an empty value the same way
        [ "$status" -eq 1 ]
        # The error names the option
        [[ "${lines[0]}" =~ ERROR.*The.${option}.option.cannot.be.empty ]]
    done
}

@test "run proxysql-admin --cluster-ssl-mode or --proxysql-ssl-mode without a CA file" {
    run sudo $WORKDIR/proxysql-admin --is-enabled --cluster-ssl-mode=VERIFY_CA
    echo "$output" >&2
    # There is no default CA for the cluster nodes
    [ "$status" -eq 1 ]
    # The error names both cluster options
    [[ "${lines[0]}" =~ ERROR.*--cluster-ssl-mode.*is.set.but.--cluster-ssl-ca.*is.not.set ]]

    run sudo $WORKDIR/proxysql-admin --is-enabled --proxysql-hostname=192.0.2.1 --proxysql-ssl-mode=VERIFY_CA
    echo "$output" >&2
    # The datadir CA is only the default for a local ProxySQL, not for 192.0.2.1
    [ "$status" -eq 1 ]
    # The error names both ProxySQL options
    [[ "${lines[0]}" =~ ERROR.*--proxysql-ssl-mode.*is.set.but.--proxysql-ssl-ca.*is.not.set ]]
}

@test "run proxysql-admin --cluster-ssl-ca or --proxysql-ssl-ca with an invalid path" {
    run sudo $WORKDIR/proxysql-admin --is-enabled --cluster-ssl-ca=$WORKDIR/missing-ca-file.pem
    echo "$output" >&2
    # A CA file that does not exist is refused before any connection
    [ "$status" -eq 1 ]
    # The error names the option
    [[ "${lines[0]}" =~ ERROR.*Could.not.find.the.--cluster-ssl-ca ]]

    run sudo $WORKDIR/proxysql-admin --is-enabled --proxysql-ssl-ca='/tmp/ca\file.pem'
    echo "$output" >&2
    # A backslash cannot be written to the mysql option file, so the path is refused
    [ "$status" -eq 1 ]
    # The error explains which characters are not allowed
    [[ "${lines[0]}" =~ ERROR.*--proxysql-ssl-ca.*cannot.contain ]]
}

@test "run proxysql-admin with CLIENT_SSL_WARNING" {
    local config_file
    config_file=$(mktemp "$WORKDIR/client_ssl_config.XXXXXX")

    # The warning is printed when the server certificates are not verified
    sed "s/^export CLIENT_SSL_WARNING=.*/export CLIENT_SSL_WARNING='yes'/" /etc/proxysql-admin.cnf > "$config_file"
    run sudo $WORKDIR/proxysql-admin --config-file="$config_file" --is-enabled
    echo "$output" >&2
    # Nothing is verified: the warning names both ProxySQL and the cluster nodes
    [[ "${lines[0]}" =~ WARNING.*not.verified.*ProxySQL,.the.cluster.nodes ]]

    run sudo $WORKDIR/proxysql-admin --config-file="$config_file" --is-enabled --cluster-ssl-ca=/etc/proxysql-admin.cnf
    echo "$output" >&2
    # The cluster is verified: the warning names only ProxySQL (the line ends with a space)
    [[ "${lines[0]}" =~ WARNING.*not.verified.*:.ProxySQL[[:space:]]*$ ]]

    # The warning is not printed with CLIENT_SSL_WARNING='no'
    sed "s/^export CLIENT_SSL_WARNING=.*/export CLIENT_SSL_WARNING='no'/" /etc/proxysql-admin.cnf > "$config_file"
    run sudo $WORKDIR/proxysql-admin --config-file="$config_file" --is-enabled
    echo "$output" >&2
    # No warning anywhere in the output
    [[ ! "$output" =~ not.verified ]]

    # Invalid value
    sed "s/^export CLIENT_SSL_WARNING=.*/export CLIENT_SSL_WARNING='maybe'/" /etc/proxysql-admin.cnf > "$config_file"
    run sudo $WORKDIR/proxysql-admin --config-file="$config_file" --is-enabled
    echo "$output" >&2
    rm -f "$config_file"
    # Only 'yes' and 'no' are accepted
    [ "$status" -eq 1 ]
    # The error names the setting
    [[ "${lines[0]}" =~ ERROR.*Invalid.CLIENT_SSL_WARNING ]]
}
