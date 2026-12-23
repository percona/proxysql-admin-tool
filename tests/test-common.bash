# Common helper file for bats test script

# The minimum required openssl version
readonly    REQUIRED_OPENSSL_VERSION="1.1.1"

# The name of the openssl binary packaged with proxysql-admin
readonly    PROXYSQL_ADMIN_OPENSSL_NAME="proxysql-admin-openssl"

declare     DEBUG_SQL_QUERY=0


function exec_sql() {
  local user=$1
  local password=$2
  local hostname=$3
  local port=$4
  local query=$5
  local args="--skip-column_names"
  local retvalue
  local retoutput

  if [[ $# -ge 6 ]]; then
    args=$6
  fi

  if [[ $DEBUG_SQL_QUERY -eq 1 ]]; then
    echo "exec_sql : $user@$hostname:$port $password ==> $query" >&2
  fi

  retoutput=$(printf "[client]\nuser=${user}\npassword=\"${password}\"\nhost=${hostname}\nport=${port}"  \
      | $PXC_BASEDIR/bin/mysql --defaults-file=/dev/stdin --protocol=tcp \
            --unbuffered --batch --silent ${args} -e "${query}")
  retvalue=$?

  if [[ $DEBUG_SQL_QUERY -eq 1 ]]; then
    local number_of_newlines=0
    local dbgoutput=$retoutput

    if [[ -n $retoutput ]]; then
      number_of_newlines=$(printf "%s" "${dbgoutput}" | wc -l)
    fi

    if [[ $retvalue -ne 0 ]]; then
      echo "--> query failed $retvalue" >&2
    elif [[ -z $dbgoutput ]]; then
      echo "--> query returned $retvalue : <query returned no data>" >&2
    elif [[ ${number_of_newlines} -eq 0 ]]; then
      echo "--> query returned $retvalue : ${dbgoutput}" >&2
    else
      echo "--> query returned $retvalue : <data follows>" >&2
      printf "%s\n" "${dbgoutput}" | while IFS= read -r line; do
        echo "----> $line" >&2
      done
    fi
  fi


  printf "%s" "${retoutput}"
  return $retvalue
}

function proxysql_exec() {
  local query=$1
  local args=""

  if [[ $# -ge 2 ]]; then
    args=$2
  fi

  exec_sql "$PROXYSQL_USERNAME" "$PROXYSQL_PASSWORD" \
           "$PROXYSQL_HOSTNAME" "$PROXYSQL_PORT" \
           "$query" "$args"

  return $?
}

function cluster_exec() {
  local query=$1
  local args=""

  if [[ $# -ge 2 ]]; then
    args=$2
  fi

  exec_sql "$CLUSTER_USERNAME" "$CLUSTER_PASSWORD" \
           "$CLUSTER_HOSTNAME" "$CLUSTER_PORT" \
           "$query" "$args"

  return $?
}

function mysql_exec() {
  local hostname=$1
  local port=$2
  local query=$3
  local args=""

  if [[ $# -ge 4 ]]; then
    args=$4
  fi

  exec_sql "$CLUSTER_USERNAME" "$CLUSTER_PASSWORD" \
           "$hostname" "$port" \
           "$query" "$args"

  return $?
}


# Returns information about the nodes in the hostgroup
#
# Globals:
#   HOSTS
#   PORTS
#   STATUS
#   COMMENTS
#   HOSTGROUPS
#   WEIGHTS
#   MAX_CONNECTIONS
#
# Arguments:
#   1: hostgroup
#
function get_node_data() {
  local hostgroup=$1
  local query=""
  local data

  HOSTS=()
  PORTS=()
  STATUS=()
  COMMENTS=()
  HOSTGROUPS=()
  WEIGHTS=()
  MAX_CONNECTIONS=()

  if [[ -n $hostgroup ]]; then
    if [[ $hostgroup =~ ',' ]]; then
      query+="hostgroup_id IN ($hostgroup)"
    else
      query+="hostgroup_id=$hostgroup"
    fi
  fi

  data=$(proxysql_exec "SELECT hostname,port,status,comment,hostgroup_id,weight,max_connections
                        FROM runtime_mysql_servers
                        WHERE $query and STATUS != 'SHUNNED'
                        ORDER BY status,hostname,port,hostgroup_id")
  local rc=$?

  if [[ $rc -ne 0 ]]; then
    return $rc
  fi

  while read line; do
    HOSTS+=($(echo -e "$line" | cut -f1))
    PORTS+=($(echo -e "$line" | cut -f2))
    STATUS+=($(echo -e "$line" | cut -f3))
    COMMENTS+=($(echo -e "$line" | cut -f4))
    HOSTGROUPS+=($(echo -e "$line" | cut -f5))
    WEIGHTS+=($(echo -e "$line" | cut -f6))
    MAX_CONNECTIONS+=($(echo -e "$line" | cut -f7))
  done< <(printf "%s\n" "$data")
}

function retrieve_reader_info() {
  get_node_data $READER_HOSTGROUP_ID
  read_host=("${HOSTS[@]}")
  read_port=("${PORTS[@]}")
  read_status=("${STATUS[@]}")
  read_comment=("${COMMENTS[@]}")
  read_hostgroup=("${HOSTGROUPS[@]}")
  read_weight=("${WEIGHTS[@]}")
  read_max_connections=("${MAX_CONNECTIONS[@]}")
}

function retrieve_writer_info() {
  local hg_id=$1
  get_node_data $hg_id
  write_host=("${HOSTS[@]}")
  write_port=("${PORTS[@]}")
  write_status=("${STATUS[@]}")
  write_comment=("${COMMENTS[@]}")
  write_hostgroup=("${HOSTGROUPS[@]}")
  write_weight=("${WEIGHTS[@]}")
  write_max_connections=("${MAX_CONNECTIONS[@]}")
}


function retrieve_slave_info() {
  local data=""

  local HOSTGROUPS=()
  local HOSTS=()
  local PORTS=()
  local STATUS=()
  local COMMENTS=()

  data=$(proxysql_exec "SELECT
                            hostgroup_id,hostname,port,status,comment
                        FROM runtime_mysql_servers
                        WHERE hostgroup_id in ($ALL_HOSTGROUPS)
                        AND comment = 'SLAVEREAD'
                        ORDER BY hostgroup_id,hostname,port,status")
  local rc=$?
  if [[ $rc -ne 0 ]]; then
    return $rc
  fi

  while read line; do
    HOSTGROUPS+=($(echo -e "$line" | cut -f1))
    HOSTS+=($(echo -e "$line" | cut -f2))
    PORTS+=($(echo -e "$line" | cut -f3))
    STATUS+=($(echo -e "$line" | cut -f4))
    COMMENTS+=($(echo -e "$line" | cut -f5))
  done< <(printf "$data\n")

  slave_hostgroup=("${HOSTGROUPS[@]}")
  slave_host=("${HOSTS[@]}")
  slave_port=("${PORTS[@]}")
  slave_status=("${STATUS[@]}")
  slave_comment=("${COMMENTS[@]}")
}

# Queries the node for it's slave status and returns the
# data in a a string with four fields:
#   master_host:slave_io_running:slave_sql_running:seconds_behind_master
# This is to get around the lack of associative array support in
# the distros.
#
# Globals:
#   slave_status
#
# Arguments:
#   1: host address
#   2: port
#
function retrieve_slavenode_status() {
  local host=$1
  local port=$2
  local status

  status=$(mysql_exec "${host}" "${port}" 'SHOW SLAVE STATUS\G' "--silent" | sed 's/ //g')

  result=""
  result+=$(echo "$status" | grep "^Master_Host:" | cut -d: -f2-)
  result+="\t"
  result+=$(echo "$status" | grep "^Slave_IO_Running:" | cut -d: -f2)
  result+="\t"
  result+=$(echo "$status" | grep "^Slave_SQL_Running:" | cut -d: -f2)
  result+="\t"
  result+=$(echo "$status" | grep "^Seconds_Behind_Master:" | cut -d: -f2)

  echo "$result"
}


function wait_for_server_start() {
  local socket=$1
  local cluster_size=$2

  for X in $( seq 0 30 ); do
    sleep 1
    if ${PXC_BASEDIR}/bin/mysqladmin -uroot -S${socket} ping > /dev/null 2>&1; then
      # Check the WSREP_READY status
      ready_status=$(${PXC_BASEDIR}/bin/mysql -uroot -$${socket} -Ns -e "show status like 'wsrep_ready'")
      if [[ -n $ready_status ]]; then
        ready_status=$(echo "$ready_status" | awk '{ print $2 }')
        if [[ $ready_status == "ON" ]]; then
          size=$(${PXC_BASEDIR}/bin/mysql -uroot -$${socket} -Ns -e "show status like 'wsrep_cluster_size'")
          if [[ -n $size ]]; then
            size=$(echo "$size" | awk '{ print $2 }')
            if [[ $size -eq $cluster_size ]]; then
              break
            fi
          fi
        fi
      fi

    fi
  done
}

function wait_for_server_shutdown() {
  local socket=$1
  local cluster_size=$2

  for X in $( seq 0 30 ); do
    sleep 1
    if ! ${PXC_BASEDIR}/bin/mysqladmin -uroot -S${socket} ping > /dev/null 2>&1; then
      return 0
    fi
  done
  return 1
}



function restart_server() {
  local restart_cmd=$1
  local restart_user=$2
  local bootstrap=""
  local pxc_datadir
  local options=""

  if [[ $# -ge 3 ]]; then
    bootstrap=$3
  fi

  local new_start_cmd=$restart_cmd

  if [[ $bootstrap == "bootstrap" ]]; then
    if echo "$restart_cmd" | grep -q -v "\-\-wsrep-new-cluster"; then
      # There is no --wsrep-new-cluster, so add it to the command line
      options+=" --wsrep-new-cluster "
    fi

    # Extract the datadir
    pxc_datadir=$(echo $restart_cmd | grep -o "\-\-datadir=[^ ]*")
    pxc_datadir=$(echo "$pxc_datadir" | cut -d'=' -f2)

    # Update the grastate.dat file to ensure that the node can bootstrap
    # Ensure that safe_to_bootstrap is set to 1
    sed -i "s/^safe_to_bootstrap:[ \t]0/safe_to_bootstrap: 1/" "${pxc_datadir}/grastate.dat"
  else
    new_start_cmd=$(echo "$new_start_cmd" | sed "s/\-\-wsrep-new-cluster//g")
  fi

  if [[ ! $new_start_cmd =~ --user=$restart_user ]]; then
    options+="--user=$restart_user"
  fi
  nohup $new_start_cmd $options 3>&- &>/dev/null &
}

function dump_nodes() {
  local lineno=$1
  local msg=$2
  echo "$lineno Dumping server info : $msg" >&2
  proxysql_exec "SELECT
                    hostgroup_id,hostname,port,status,comment,weight
                 FROM mysql_servers
                 WHERE hostgroup_id IN ($ALL_HOSTGROUPS)
                 ORDER BY hostgroup_id,status,hostname,port" >&2
  echo "" >&2
}

function dump_runtime_nodes() {
  local lineno=$1
  local msg=$2
  echo "$lineno Dumping runtime server info : $msg" >&2
  proxysql_exec "SELECT hostgroup_id,hostname,port,status,comment,weight
                 FROM runtime_mysql_servers
                 WHERE hostgroup_id IN ($ALL_HOSTGROUPS)
                 ORDER BY hostgroup_id,status,hostname,port" >&2
  echo "" >&2
}

function require_pxc_maint_mode() {
  if [[ $MYSQL_VERSION =~ ^5.5 || $MYSQL_VERSION =~ ^5.6 ]]; then
    skip "requires pxc_maint_mode"
  fi
}



# Returns the version string in a standardized format
# Input "1.2.3" => echoes "010203"
# Wrongly formatted values => echoes "000000"
#
# Globals:
#   None
#
# Arguments:
#   Parameter 1: a version string
#                like "5.1.12"
#                anything after the major.minor.revision is ignored
# Outputs:
#   A string that can be used directly with string comparisons.
#   So, the string "5.1.12" is transformed into "050112"
#   Note that individual version numbers can only go up to 99.
#
function normalize_version()
{
    local major=0
    local minor=0
    local patch=0

    # Only parses purely numeric version numbers, 1.2.3
    # Everything after the first three values are ignored
    if [[ $1 =~ ^([0-9]+)\.([0-9]+)\.?([0-9]*)([^ ])* ]]; then
        major=${BASH_REMATCH[1]}
        minor=${BASH_REMATCH[2]}
        patch=${BASH_REMATCH[3]}
    fi

    printf %02d%02d%02d $major $minor $patch
}


# Compares two version strings
#   The version strings passed in will be normalized to a
#   string-comparable version.
#
# Globals:
#   None
#
# Arguments:
#   Parameter 1: The left-side of the comparison (for example: "5.7.25")
#   Parameter 2: the comparison operation
#                   '>', '>=', '=', '==', '<', '<=', "!="
#   Parameter 3: The right-side of the comparison (for example: "5.7.24")
#
# Returns:
#   Returns 0 (success) if param1 op param2
#   Returns 1 (failure) otherwise
#
function compare_versions()
{
    local version_1="$1"
    local op=$2
    local version_2="$3"

    if [[ -z $version_1 || -z $version_2 ]]; then
        echo "$LINENO : Missing version string in comparison" >&2
        echo -e "-- left-side:$version_1  operation:$op  right-side:$version_2" >&2
        return 1
    fi

    version_1="$( normalize_version "$version_1" )"
    version_2="$( normalize_version "$version_2" )"

    if [[ ! " = == > >= < <= != " =~ " $op " ]]; then
        echo "$LINENO : Unknown operation : $op" >&2
        echo -e "-- Must be one of : = == > >= < <=" >&2
        return 1
    fi

    [[ $op == "<"  &&   $version_1 <  $version_2 ]] && return 0
    [[ $op == "<=" && ! $version_1 >  $version_2 ]] && return 0
    [[ $op == "="  &&   $version_1 == $version_2 ]] && return 0
    [[ $op == "==" &&   $version_1 == $version_2 ]] && return 0
    [[ $op == ">"  &&   $version_1 >  $version_2 ]] && return 0
    [[ $op == ">=" && ! $version_1 <  $version_2 ]] && return 0
    [[ $op == "!=" &&   $version_1 != $version_2 ]] && return 0

    return 1
}



# Looks for a version of OpenSSL 1.1.1
#   This could be openssl, openssl11, or the proxysql-admin-openssl binary.
#
# Globals:
#   REQUIRED_OPENSSL_VERSION
#   PROXYSQL_ADMIN_OPENSSL_NAME
#
# Arguments:
#   Parameter 1: the lineno where this function was called
#
# Returns 0 if a binary was found (with version 1.1.1+)
#   and writes the path to the binary to stdout
# Returns 1 otherwise (and prints out its own error message)
#
function find_openssl_binary()
{
  local lineno=$1
  local path_to_openssl
  local openssl_executable=""
  local value
  local openssl_version

  # Check for the proper version of the executable
  path_to_openssl=$(which openssl 2> /dev/null)
  if [[ $? -eq 0 && -n ${path_to_openssl} && -e ${path_to_openssl} ]]; then

    # We found a possible binary, check the version
    value=$(${path_to_openssl} version)
    openssl_version=$(expr match "$value" '.*[ \t]\+\([0-9]\+\.[0-9]\+\.[0-9]\+\)[^0-9].*')

    # Extract the version from version string
    if compare_versions "${openssl_version}" ">=" "$REQUIRED_OPENSSL_VERSION"; then
      openssl_executable=${path_to_openssl}
    fi
  fi

  # If we haven't found an acceptable openssl, look for openssl11
  if [[ -z $openssl_executable ]]; then
    # Check for openssl 1.1 executable (if installed alongside 1.0)
    openssl_executable=$(which openssl11 2> /dev/null)
  fi

  # If we haven't found openssl/openssl11 look for our own binary
  if [[ -z $openssl_executable ]]; then
    openssl_executable=$(which "${WORKDIR}/${PROXYSQL_ADMIN_OPENSSL_NAME}" 2> /dev/null)
  fi

  if [[ -z $openssl_executable ]]; then
    echo -e "$LINENO : Could not find a v${REQUIRED_OPENSSL_VERSION}+ OpenSSL executable in the path." \
                  "\n-- Please check that OpenSSL v${REQUIRED_OPENSSL_VERSION} or greater is installed and in the path." >&2
    return 1
  fi

  # Verify the openssl versions
  value=$(${openssl_executable} version)

  # Extract the version from version string
  openssl_version=$(expr match "$value" '.*[ \t]\+\([0-9]\+\.[0-9]\+\.[0-9]\+\)[^0-9].*')

  if compare_versions "$openssl_version" "<" "$REQUIRED_OPENSSL_VERSION"; then
    echo -e "$LINENO : Could not find OpenSSL with the required version. required:${REQUIRED_OPENSSL_VERSION} found:${openssl_version}" \
                  "\n-- Please check that OpenSSL v${REQUIRED_OPENSSL_VERSION} or greater is installed and in the path." >& 2
    return 1
  fi

  echo "$LINENO : Found openssl executable:${openssl_executable} ${openssl_version}" >&2

  printf "%s" "${openssl_executable}"
  return 0
}

# Creates a self-signed CA certificate that did not sign any of the
# server certificates (used to check that verification fails)
#
# Arguments:
#   1: the directory for the CA files
#
# Outputs:
#   The path to the CA certificate file
#
function create_unrelated_ca() {
  local dir=$1
  local openssl_binary

  openssl_binary=$(find_openssl_binary "$LINENO") || return 1
  "$openssl_binary" req -x509 -newkey rsa:2048 -nodes -days 1 \
      -subj "/CN=proxysql_admin_unrelated_test_ca" \
      -keyout "$dir/unrelated-ca-key.pem" -out "$dir/unrelated-ca.pem" >/dev/null 2>&1 || return 1
  printf "%s" "$dir/unrelated-ca.pem"
}

# Makes sure that ProxySQL accepts SSL connections (on the admin interface)
#
# Outputs:
#   The previous value of mysql-have_ssl (to be passed to restore_proxysql_have_ssl)
#
function enable_proxysql_have_ssl() {
  local have_ssl

  have_ssl=$(proxysql_exec "SELECT variable_value FROM global_variables WHERE variable_name='mysql-have_ssl'") || return 1
  proxysql_exec "SET mysql-have_ssl='true'; LOAD MYSQL VARIABLES TO RUNTIME" || return 1
  printf "%s" "$have_ssl"
}

# Restores the value of mysql-have_ssl
#
# Arguments:
#   1: the value returned by enable_proxysql_have_ssl
#
function restore_proxysql_have_ssl() {
  local have_ssl=$1

  [[ -z $have_ssl ]] && return 0
  proxysql_exec "SET mysql-have_ssl='$have_ssl'; LOAD MYSQL VARIABLES TO RUNTIME"
}

# Records the directory of the test server certificates while they are
# installed, so that restore_test_server_certs can run from teardown
# after a failed test.
# (-g: bats loads this file from inside a function)
declare -g  TEST_SERVER_CERTS_STATE="$WORKDIR/client_ssl_test_certs.state"

# Creates a test CA and two server certificates signed by it:
#   server-cert.pem / server-key.pem
#     issued for the host names used by the tests: localhost, 127.0.0.1,
#     ::1, CLUSTER_HOSTNAME and PROXYSQL_HOSTNAME
#   wrong-host-cert.pem / wrong-host-key.pem
#     issued for a host name that is never used (wrong-host.invalid)
# The files are given to the owner of $WORKDIR (the user that runs the
# PXC nodes and ProxySQL), so that the servers can read them.
#
# Arguments:
#   1: the directory for the certificate files
#
function create_test_server_certs() {
  local dir=$1
  local openssl_binary host sans=""
  local -A seen=()

  openssl_binary=$(find_openssl_binary "$LINENO") || return 1

  for host in localhost 127.0.0.1 ::1 "$CLUSTER_HOSTNAME" "$PROXYSQL_HOSTNAME"; do
    [[ -z $host || -n ${seen[$host]+x} ]] && continue
    seen[$host]=1
    if [[ $host =~ ^[0-9.]+$ || $host == *:* ]]; then
      sans+="${sans:+,}IP:$host"
    else
      sans+="${sans:+,}DNS:$host"
    fi
  done

  "$openssl_binary" req -x509 -newkey rsa:2048 -nodes -days 1 \
      -subj "/CN=proxysql_admin_test_ca" \
      -keyout "$dir/ca-key.pem" -out "$dir/ca.pem" >/dev/null 2>&1 || return 1

  printf 'subjectAltName=%s\nbasicConstraints=CA:FALSE\n' "$sans" > "$dir/server.ext"
  printf 'subjectAltName=DNS:wrong-host.invalid\nbasicConstraints=CA:FALSE\n' > "$dir/wrong-host.ext"

  local name
  for name in server wrong-host; do
    "$openssl_binary" req -newkey rsa:2048 -nodes -subj "/CN=proxysql_admin_test_$name" \
        -keyout "$dir/$name-key.pem" -out "$dir/$name.csr" >/dev/null 2>&1 || return 1
    "$openssl_binary" x509 -req -in "$dir/$name.csr" -days 1 \
        -CA "$dir/ca.pem" -CAkey "$dir/ca-key.pem" -CAcreateserial \
        -extfile "$dir/$name.ext" -out "$dir/$name-cert.pem" >/dev/null 2>&1 || return 1
  done

  chmod 600 "$dir"/*-key.pem
  chown -R "$(stat -c '%u:%g' "$WORKDIR")" "$dir"
}

# Makes PXC nodes use a test server certificate for client connections
# (SET GLOBAL ssl_ca/ssl_cert/ssl_key + ALTER INSTANCE RELOAD TLS).
# The cluster traffic keeps using the certificates loaded at startup.
# The original settings are saved the first time (see restore_test_server_certs).
#
# Arguments:
#   1: the directory from create_test_server_certs
#   2: the certificate name: server or wrong-host
#   3..: the node ports
#
function install_pxc_test_certs() {
  local dir=$1
  local name=$2
  local port
  shift 2

  printf "%s" "$dir" > "$TEST_SERVER_CERTS_STATE" || return 1
  for port in "$@"; do
    if ! grep -q "^$port " "$dir/pxc-original" 2>/dev/null; then
      mysql_exec "$HOST_IP" "$port" "SELECT CONCAT_WS(' ', @@port, @@ssl_ca, @@ssl_cert, @@ssl_key)" >> "$dir/pxc-original" || return 1
      echo >> "$dir/pxc-original"
    fi
    mysql_exec "$HOST_IP" "$port" "SET GLOBAL ssl_ca='$dir/ca.pem';
                                   SET GLOBAL ssl_cert='$dir/$name-cert.pem';
                                   SET GLOBAL ssl_key='$dir/$name-key.pem';
                                   ALTER INSTANCE RELOAD TLS" || return 1
  done
}

# Makes ProxySQL use a test server certificate: replaces the files in the
# ProxySQL datadir (proxysql-ca.pem is replaced with the test CA) and runs
# PROXYSQL RELOAD TLS.
# The original files are saved the first time (see restore_test_server_certs).
#
# Arguments:
#   1: the directory from create_test_server_certs
#   2: the certificate name: server or wrong-host
#
function install_proxysql_test_certs() {
  local dir=$1
  local name=$2
  local file

  printf "%s" "$dir" > "$TEST_SERVER_CERTS_STATE" || return 1
  if [[ ! -d $dir/proxysql-original ]]; then
    mkdir "$dir/proxysql-original" || return 1
    for file in proxysql-ca.pem proxysql-cert.pem proxysql-key.pem; do
      cp -p "$PROXYSQL_DATADIR/$file" "$dir/proxysql-original/" || return 1
    done
  fi

  # cat keeps the owner and permissions of the files in the datadir
  cat "$dir/ca.pem" > "$PROXYSQL_DATADIR/proxysql-ca.pem" || return 1
  cat "$dir/$name-cert.pem" > "$PROXYSQL_DATADIR/proxysql-cert.pem" || return 1
  cat "$dir/$name-key.pem" > "$PROXYSQL_DATADIR/proxysql-key.pem" || return 1
  proxysql_exec "PROXYSQL RELOAD TLS" >/dev/null
}

# Restores the certificates replaced by install_pxc_test_certs and
# install_proxysql_test_certs, and removes the test certificate directory.
# Does nothing if no test certificates are installed (safe to call from
# teardown).
#
# Returns:
#   0 if everything was restored (or nothing was installed)
#   1 otherwise
#
function restore_test_server_certs() {
  local dir port ssl_ca ssl_cert ssl_key file current
  local rc=0

  [[ -n $TEST_SERVER_CERTS_STATE ]] || return 1
  [[ -f $TEST_SERVER_CERTS_STATE ]] || return 0
  dir=$(cat "$TEST_SERVER_CERTS_STATE")

  if [[ -f $dir/pxc-original ]]; then
    while read -r port ssl_ca ssl_cert ssl_key; do
      [[ -z $port ]] && continue
      mysql_exec "$HOST_IP" "$port" "SET GLOBAL ssl_ca='$ssl_ca';
                                     SET GLOBAL ssl_cert='$ssl_cert';
                                     SET GLOBAL ssl_key='$ssl_key';
                                     ALTER INSTANCE RELOAD TLS" || rc=1
      current=$(mysql_exec "$HOST_IP" "$port" "SELECT @@ssl_cert")
      [[ $current == "$ssl_cert" ]] || rc=1
    done < "$dir/pxc-original"
  fi

  if [[ -d $dir/proxysql-original ]]; then
    for file in proxysql-ca.pem proxysql-cert.pem proxysql-key.pem; do
      cat "$dir/proxysql-original/$file" > "$PROXYSQL_DATADIR/$file" || rc=1
    done
    proxysql_exec "PROXYSQL RELOAD TLS" >/dev/null || rc=1
  fi

  if [[ $rc -eq 0 ]]; then
    rm -rf "$dir"
    rm -f "$TEST_SERVER_CERTS_STATE"
  fi
  return $rc
}
