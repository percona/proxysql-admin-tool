## proxysql-admin setup tests
#

#
# Variable initialization
#
source /etc/proxysql-admin.cnf
PXC_BASEDIR=$WORKDIR/pxc-bin
PROXYSQL_BASEDIR=$WORKDIR/proxysql-bin
ALL_HOSTGROUPS="$WRITER_HOSTGROUP_ID,$READER_HOSTGROUP_ID,$BACKUP_WRITER_HOSTGROUP_ID,$OFFLINE_HOSTGROUP_ID"

# Declare some GLOBALS
# These are used to return data from get_node_data()
declare HOSTS=()
declare PORTS=()
declare STATUS=()
declare HOSTGROUPS=()
declare COMMENTS=()
declare WEIGHTS=()
declare MAX_CONNECTIONS=()

load test-common

WSREP_CLUSTER_NAME=$(cluster_exec "select @@wsrep_cluster_name" 2> /dev/null)
if [[ $WSREP_CLUSTER_NAME == "cluster_one" ]]; then
  PORT_1=4110
  PORT_2=4120
  PORT_3=4130
  ASYNC_PORT=4190
else
  PORT_1=4210
  PORT_2=4220
  PORT_3=4230
  ASYNC_PORT=4290
fi

if [[ $USE_IPVERSION == "v6" ]]; then
  HOST_IP="::1"
else
  HOST_IP="127.0.0.1"
fi

# Runs after every test: if a test failed while the PXC nodes or ProxySQL
# used test server certificates, put the original certificates back
teardown() {
  restore_test_server_certs
}


@test "run proxysql-admin -d ($WSREP_CLUSTER_NAME)" {
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin -d
  echo "$output" >&2
  [ "$status" -eq  0 ]
}


@test "run proxysql-admin -e ($WSREP_CLUSTER_NAME)" {
  local pre_report_interval
  pre_report_interval=$(proxysql_exec \
                        "SELECT variable_value
                          FROM runtime_global_variables
                          WHERE
                            variable_name = 'mysql-monitor_galera_healthcheck_interval'" |
                      grep -v variable_value)

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin -e  <<< 'n'
  echo "$output" >&2
  [ "$status" -eq  0 ]

  # Need some time for this to converge
  sleep 10

  # Test for default values
  local report_interval
  report_interval=$(proxysql_exec \
                      "SELECT variable_value
                        FROM runtime_global_variables
                        WHERE
                          variable_name = 'mysql-monitor_galera_healthcheck_interval'" |
                    grep -v variable_value)
  echo "report_interval:$report_interval expected:$pre_report_interval" >&2
  [ "$report_interval" -eq $pre_report_interval ]

  local data
  data=$(proxysql_exec \
          "SELECT
            writer_hostgroup,
            backup_writer_hostgroup,
            reader_hostgroup,
            offline_hostgroup,
            active,
            max_writers,
            writer_is_also_reader,
            max_transactions_behind
          FROM
            mysql_galera_hostgroups
          WHERE
            writer_hostgroup =$WRITER_HOSTGROUP_ID" "--silent --skip-column-names")
  local writer_hg reader_hg offline_hg backup_writer_hg
  local active max_writers writer_is_also_reader max_transactions_behind
  writer_hg=$(echo "$data" | cut -f1)
  backup_writer_hg=$(echo "$data" | cut -f2)
  reader_hg=$(echo "$data" | cut -f3)
  offline_hg=$(echo "$data" | cut -f4)

  echo "writer_hg:$writer_hg expected:$WRITER_HOSTGROUP_ID" >&2
  echo "reader_hg:$reader_hg expected:$READER_HOSTGROUP_ID" >&2
  echo "backup_wrter_hg:$backup_writer_hg expected:$BACKUP_WRITER_HOSTGROUP_ID" >&2
  echo "offline_hg:$offline_hg expected:$OFFLINE_HOSTGROUP_ID" >&2
  [[ $writer_hg -eq $WRITER_HOSTGROUP_ID ]]
  [[ $backup_writer_hg -eq $BACKUP_WRITER_HOSTGROUP_ID ]]
  [[ $reader_hg -eq $READER_HOSTGROUP_ID ]]
  [[ $offline_hg -eq $OFFLINE_HOSTGROUP_ID ]]

  active=$(echo "$data" | cut -f5)
  max_writers=$(echo "$data" | cut -f6)
  writer_is_also_reader=$(echo "$data" | cut -f7)
  max_transactions_behind=$(echo "$data" | cut -f8)

  echo "active:$active expected:1" >&2
  echo "max_writers:$active expected:1" >&2
  echo "writer_is_also_reader:$active expected:2" >&2
  echo "max_transactions_behind:$active expected:100" >&2
  [[ $active -eq 1 ]]
  [[ $max_writers -eq 1 ]]
  [[ $writer_is_also_reader -eq 2 ]]
  [[ $max_transactions_behind -eq 100 ]]
}


@test "run proxysql-admin --update-mysql-version ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ update_mysql_version ]] && skip;

  DEBUG_SQL_QUERY=1
  local mysql_version=$(mysql_exec "$HOST_IP" "$PORT_3" "SELECT VERSION();" | tail -1 | cut -d'-' -f1)
  local proxysql_mysql_version=$(proxysql_exec "select variable_value from runtime_global_variables where variable_name like 'mysql-server_version'" | awk '{print $0}')
  echo "$LINENO: mysql_version:$mysql_version  proxysql_mysql_version:$proxysql_mysql_version" >&2
  [[ -n $mysql_version ]]
  [[ -n $proxysql_mysql_version ]]

  if [[ $mysql_version != $proxysql_mysql_version ]]; then
  
    run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --update-mysql-version
    echo "$output" >&2
    [ "$status" -eq  0 ]

    mysql_version=$(mysql_exec "$HOST_IP" "$PORT_3" "SELECT VERSION();" | tail -1 | cut -d'-' -f1)
    proxysql_mysql_version=$(proxysql_exec "select variable_value from runtime_global_variables where variable_name like 'mysql-server_version'" | awk '{print $0}')
    echo "$LINENO: mysql_version:$mysql_version  proxysql_mysql_version:$proxysql_mysql_version" >&2
    [ "$mysql_version" = "$proxysql_mysql_version" ]
  else
    run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --update-mysql-version
    echo "$output" >&2
    [ "$status" -eq  0 ]
  fi
}

@test "run the check for --adduser ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ adduser ]] && skip;
  DEBUG_SQL_QUERY=1

  printf "proxysql_test_user1\ntest_user\ny" | sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --adduser --debug >&2
  [[ $? -eq 0 ]]

  run_check_user_command=$(proxysql_exec "select 1 from runtime_mysql_users where username='proxysql_test_user1'" | head -1 | awk '{print $0}')
  [ "$run_check_user_command" -eq 1 ]
}

@test "run proxysql-admin --syncusers --add-query-rule ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ add_query_rule ]] && skip;

  # Check whether user and query rule exists in  ProxySQL DB
  DEBUG_SQL_QUERY=1
  run_check_user=$(proxysql_exec "select 1 from runtime_mysql_users where username='test_query_rule'" | awk '{print $0}')
  run_query_rule=$(proxysql_exec "select 1 from runtime_mysql_query_rules where username='test_query_rule'" | awk '{print $0}')
  echo "$LINENO : Check query rule user count(test_query_rule) found:$run_check_user expect:0"  >&2
  [[ "$run_check_user" -eq 0 ]]
  echo "$LINENO : Check query rule count for user(test_query_rule) found:$run_query_rule expect:0"  >&2
  [[ "$run_query_rule" -eq 0 ]]

  mysql_exec "$HOST_IP" "$PORT_3" "CREATE USER test_query_rule@'%' IDENTIFIED WITH ${AUTH_PLUGIN} BY 'test';"
  # Give the cluster some time for this to replicate
  sleep 3

  # Check to see if the user has replicated to a different node
  mysql_user_count=$(mysql_exec "$HOST_IP" "$PORT_1" "select count(*) from mysql.user where user='test_query_rule'")
  echo "$LINENO" "cluster count for user test_query_rule found:${mysql_user_count}  expect:1" >&2
  [[ $mysql_user_count -eq 1 ]]

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --syncusers --add-query-rule
  echo "$output" >&2
  [ "$status" -eq  0 ]

  local len=${#lines[@]}
  local pattern_found=0

  for i in $(seq 0 $((len - 1))); do
    if [[ "${lines[$i]}" =~ "Added query rule for user: test_query_rule" ]]; then
      pattern_found=1
    fi
  done

  [[ $pattern_found -eq 1 ]]

  run_write_hg_query_rule_user=$(proxysql_exec "select 1 from runtime_mysql_query_rules where username='test_query_rule' and match_digest='^SELECT.*FOR UPDATE'" | awk '{print $0}')
  echo "$LINENO : Query rule count for user 'test_query_rule' with writer hostgroup found:$run_write_hg_query_rule_user expect:1"  >&2
  [[ $run_write_hg_query_rule_user -eq 1 ]]
  run_read_hg_query_rule_user=$(proxysql_exec "select 1 from runtime_mysql_query_rules where username='test_query_rule' and match_digest='^SELECT '" | awk '{print $0}')
  echo "$LINENO : Query rule count for user 'test_query_rule' with reader hostgroup found:$run_read_hg_query_rule_user expect:1"  >&2
  [[ $run_read_hg_query_rule_user -eq 1 ]]
  
  # Dropping user 'test_query_rule' from MySQL server to test the query rule delete operation 
  mysql_exec "$HOST_IP" "$PORT_3" "drop user test_query_rule@'%';"
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --syncusers --add-query-rule
  echo "$output" >&2
  [ "$status" -eq  0 ]
  run_check_user=$(proxysql_exec "select 1 from runtime_mysql_users where username='test_query_rule'" | awk '{print $0}')
  run_query_rule=$(proxysql_exec "select 1 from runtime_mysql_query_rules where username='test_query_rule'" | awk '{print $0}')
  echo "$LINENO : Check query rule user count(test_query_rule) found:$run_check_user expect:0"  >&2
  [[ "$run_check_user" -eq 0 ]]
  echo "$LINENO : Check query rule count for user(test_query_rule) found:$run_query_rule expect:0"  >&2
  [[ "$run_query_rule" -eq 0 ]]
}

@test "run the check for --syncusers ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ syncusers_basic ]] && skip;

  local mysql_version=$(cluster_exec "select @@version")
  local pass_field
  if [[ $mysql_version =~ ^5.6 ]]; then
    pass_field="password"
  else
    pass_field="authentication_string"
  fi
  cluster_user_count=$(cluster_exec "select count(distinct user) from mysql.user where ${pass_field} != '' and user not in ('admin') and user not like 'mysql.%' and user not like 'percona.%'" -Ns)

  # HACK: this mismatch occurs because we are running the tests for cluster_two
  # right after the test for cluster_one (multi-cluster scenario), so the
  # user counts will be off (because user cluster_one will still be in proxysql users).
  if [[ $WSREP_CLUSTER_NAME == "cluster_two" ]]; then
    proxysql_user_count=$(proxysql_exec "select count(distinct username) from runtime_mysql_users where username not in ('cluster_one') and username not like 'percona.%'" | awk '{print $0}')
  else
    proxysql_user_count=$(proxysql_exec "select count(distinct username) from runtime_mysql_users where username not like 'percona.%'" | awk '{print $0}')
  fi

  # Dump the user lists for debugging
  echo "cluster users" >&2
  cluster_exec "select user,host from mysql.user where ${pass_field} != '' and user not in ('admin') and user not like 'percona.%' and user not like 'mysql.%'" >&2
  echo "" >&2
  echo "proxysql users" >&2
  proxysql_exec "select * from runtime_mysql_users" "-t" >&2
  echo "" >&2

  echo "cluster_user_count:$cluster_user_count  proxysql_user_count:$proxysql_user_count" >&2
  [ "$cluster_user_count" -eq "$proxysql_user_count" ]
}

@test "test if default schema is preserved when password update is synced using syncusers ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ user_sync_password_update ]] && skip;

  local user="test_user"
  local initial_password="InitialPass1!"
  local updated_password="UpdatedPass2!"
  local default_schema="test_schema"

  # Step 1: Create the user in MySQL
  echo "$LINENO: Creating user '$user' in MySQL" >&2
  mysql_exec "$HOST_IP" "$PORT_3" "CREATE USER '$user'@'%' IDENTIFIED WITH ${AUTH_PLUGIN} BY '$initial_password';"
  mysql_exec "$HOST_IP" "$PORT_3" "GRANT ALL PRIVILEGES ON *.* TO '$user'@'%';"
  sleep 3  # Allow replication

  # Verify the user exists in MySQL
  mysql_user_count=$(mysql_exec "$HOST_IP" "$PORT_1" "SELECT COUNT(*) FROM mysql.user WHERE user='$user';")
  echo "$LINENO: MySQL user count for '$user': $mysql_user_count" >&2
  [[ $mysql_user_count -eq 1 ]]

  # Step 2: Sync the user to ProxySQL
  echo "$LINENO: Syncing user '$user' to ProxySQL" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --syncusers
  echo "$output" >&2
  [ "$status" -eq 0 ]

  # Verify the user exists in ProxySQL (runtime_mysql_users table)
  proxysql_user_count=$(proxysql_exec "SELECT COUNT(*) FROM runtime_mysql_users WHERE username='$user'" | awk '{print $0}')
  echo "$LINENO: ProxySQL user count for '$user': $proxysql_user_count" >&2
  [[ $proxysql_user_count -ne 0 ]]

  # Step 3: Add a default schema in ProxySQL
  echo "$LINENO: Adding default schema '$default_schema' for user '$user' in ProxySQL" >&2
  proxysql_exec "UPDATE mysql_users SET default_schema='$default_schema' WHERE username='$user'; LOAD MYSQL USERS TO RUNTIME;"
  proxysql_schema=$(proxysql_exec "SELECT default_schema FROM runtime_mysql_users WHERE username='$user'" | awk 'NR==1 {print $1}')
  echo "$LINENO: ProxySQL default schema for '$user': $proxysql_schema and actual $default_schema: $default_schema" >&2
  [[ "$proxysql_schema" == "$default_schema" ]]

  # Step 4: Update the user's password in MySQL
  echo "$LINENO: Updating password for user '$user' in MySQL" >&2
  mysql_exec "$HOST_IP" "$PORT_3" "ALTER USER '$user'@'%' IDENTIFIED BY '$updated_password';"
  sleep 3  # Allow replication

  # Step 5: Sync the updated password to ProxySQL
  echo "$LINENO: Syncing updated password for user '$user' to ProxySQL" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --syncusers
  echo "$output" >&2
  [ "$status" -eq 0 ]

  # Verify the default schema property remains unchanged
  proxysql_exec "LOAD MYSQL USERS TO RUNTIME;"
  proxysql_schema_after_update=$(proxysql_exec "SELECT default_schema FROM mysql_users WHERE username='$user'" | awk 'NR==1 {print $1}')
  echo "$LINENO: ProxySQL default schema for '$user' after password update: $proxysql_schema_after_update" >&2
  [[ "$proxysql_schema_after_update" == "$default_schema" ]]

  # Cleanup: Remove the user from MySQL and ProxySQL
  echo "$LINENO: Cleaning up user '$user'" >&2
  mysql_exec "$HOST_IP" "$PORT_3" "DROP USER '$user'@'%';"
  proxysql_exec "DELETE FROM mysql_users WHERE username='$user'; LOAD MYSQL USERS TO RUNTIME;"
}

@test "run proxysql-admin --syncusers --server ($WSREP_CLUSTER_NAME) (many users)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ syncusers_big ]] && skip;

  local mysql_version=$(cluster_exec "select @@version")
  local pass_field
  if [[ $mysql_version =~ ^5.6 ]]; then
    pass_field="password"
  else
    pass_field="authentication_string"
  fi
  cluster_user_count=$(cluster_exec "select count(distinct user) from mysql.user where ${pass_field} != '' and user not in ('admin') and user not like 'mysql.%' and user not like 'percona.%'" -Ns)

  # HACK: this mismatch occurs because we are running the tests for cluster_two
  # right after the test for cluster_one (multi-cluster scenario), so the
  # user counts will be off (because user cluster_one will still be in proxysql users).
  if [[ $WSREP_CLUSTER_NAME == "cluster_two" ]]; then
    proxysql_user_count=$(proxysql_exec "select count(distinct username) from runtime_mysql_users where username not in ('cluster_one') and username not like 'percona.%'" | awk '{print $0}')
  else
    proxysql_user_count=$(proxysql_exec "select count(distinct username) from runtime_mysql_users where username not like 'percona.%'" | awk '{print $0}')
  fi

  # Verify that the user is not in ProxySQL
  proxysql_count=$(proxysql_exec "select count(distinct username) from mysql_users where username='${server_user}'")
  [[ $proxysql_count -eq 0 ]]

  # Create 1000 users on PXC
  echo "Creating 1000 mysql users"
  for i in $(seq -w 1 1000)
  do
    mysql_exec "$HOST_IP" "$PORT_3" "CREATE USER 'a - u0$i'@'%' IDENTIFIED WITH ${AUTH_PLUGIN} BY 'Secret1!';"
  done

  # Give the cluster some time for this to replicate
  sleep 3

  # Check to see if the user has replicated to a different node
  mysql_user_count=$(mysql_exec "$HOST_IP" "$PORT_1" "select count(*) from mysql.user where user like 'a - %'")
  echo "mysql_count: $mysql_user_count"
  [[ $mysql_user_count -eq 1000 ]]

  start_time=$(date +%s)

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --syncusers

  end_time=$(date +%s)

  time_taken=$((end_time - start_time))

  echo "time taken: $time_taken seconds"
  # Expected time to process 1000 users is about 25 seconds.
  # For this test, lets assume that it takes less than 4 minutes.
  [[ $time_taken -le 240 ]]

  echo "$output" >&2
  [ "$status" -eq  0 ]

  # Verify that the user has been added to ProxySQL
  proxysql_count=$(proxysql_exec "select count(distinct username) from mysql_users where username like 'a - %'")
  [[ $proxysql_count -eq 1000 ]]

  # Cleanup by removing the user on the async node
  # DROP 1000 users on PXC
  for i in $(seq -w 1 1000)
  do
    mysql_exec "$HOST_IP" "$PORT_3" "DROP USER 'a - u0$i'@'%';"
  done

  # Give the cluster some time for this to replicate
  sleep 3

  # Check to see if the user has replicated to a different node
  mysql_user_count=$(mysql_exec "$HOST_IP" "$PORT_1" "select count(*) from mysql.user where user like 'a - %'")
  [[ $mysql_user_count -eq 0 ]]

  start_time=$(date +%s)

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --syncusers

  end_time=$(date +%s)

  time_taken=$((end_time - start_time))

  # Expected time to process 1000 users is about 25 seconds.
  # For this test, lets assume that it takes less than 3 minutes.
  [[ $time_taken -le 150 ]]

  # Verify that the user has been removed from ProxySQL
  proxysql_count=$(proxysql_exec "select count(distinct username) from mysql_users where username like 'a - %'")
  [[ $proxysql_count -eq 0 ]]
}


@test "run proxysql-admin --syncusers --server ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ syncusers_server ]] && skip;

  local server_user
  local proxysql_count
  server_user="${WSREP_CLUSTER_NAME}_slave"

  DEBUG_SQL_QUERY=1

  # Verify that the user is not in ProxySQL
  proxysql_count=$(proxysql_exec "select count(distinct username) from mysql_users where username='${server_user}'")
  [[ $proxysql_count -eq 0 ]]

  # Create a user on the async node
  mysql_exec "$HOST_IP" "$ASYNC_PORT" "CREATE USER '${server_user}'@'%' IDENTIFIED WITH ${AUTH_PLUGIN} BY 'passwd';"

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --syncusers --server=${HOST_IP}:${ASYNC_PORT}
  echo "$output" >&2
  [ "$status" -eq  0 ]

  # Verify that the user has been added to ProxySQL
  proxysql_count=$(proxysql_exec "select count(distinct username) from mysql_users where username='${server_user}'")
  [[ $proxysql_count -eq 1 ]]

  # Cleanup by removing the user on the async node
  mysql_exec "$HOST_IP" "$ASYNC_PORT" "DROP USER '${WSREP_CLUSTER_NAME}_slave'@'%';"

  # Remove the user from proxysql
  proxysql_exec "delete from mysql_users where username='${server_user}'; load mysql users to runtime"
}

@test "run proxysql-admin --sync-multi-cluster-users --server ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ syncusers_multicluster_server ]] && skip;

  local server_user
  local proxysql_count
  server_user="${WSREP_CLUSTER_NAME}_slave"

  # Verify that the user is not in ProxySQL
  proxysql_count=$(proxysql_exec "select count(distinct username) from mysql_users where username='${server_user}'")
  [[ $proxysql_count -eq 0 ]]

  # Create a user on the async node
  mysql_exec "$HOST_IP" "$ASYNC_PORT" "CREATE USER '${server_user}'@'%' IDENTIFIED WITH ${AUTH_PLUGIN} BY 'passwd';"

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --sync-multi-cluster-users --server=${HOST_IP}:${ASYNC_PORT}
  echo "$output" >&2
  [ "$status" -eq  0 ]

  # Verify that the user has been added to ProxySQL
  proxysql_count=$(proxysql_exec "select count(distinct username) from mysql_users where username='${server_user}'")
  [[ $proxysql_count -eq 1 ]]

  # Cleanup by removing the user on the async node
  mysql_exec "$HOST_IP" "$ASYNC_PORT" "DROP USER '${WSREP_CLUSTER_NAME}_slave'@'%'"

  # Remove the user from proxysql
  proxysql_exec "delete from mysql_users where username='${server_user}'; load mysql users to runtime"
}


@test "run the check for --quick-demo ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ quick_demo ]] && skip;

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin  --enable \
      --writer-hg=10 --reader-hg=11 --backup-writer-hg=12 \
      --offline-hg=13 --quick-demo <<< n
  echo "$output" >&2
  [ "$status" -eq 0 ]
  [ "${lines[7]}" = "You have selected No. Terminating." ]
}

@test "run the check for --force ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ force ]] && skip;

  # Cleaning existing configuration to test --force option as normal run
  dump_runtime_nodes $LINENO "before disable"
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]

  dump_runtime_nodes $LINENO "before enable --force"
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin  --enable --force <<< n
  echo "$output" >&2
  [ "$status" -eq 0 ]
  sleep 10
  
  dump_runtime_nodes $LINENO "after enable"

  # Check the status of the system
  dump_runtime_nodes $LINENO "before count"
  # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:2" >&2
  [ "$proxysql_cluster_count" -eq 2 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:2"  >&2
  [ "$proxysql_cluster_count" -eq 2 ]
  
  # Run 'proxysql-admin --enable --force' without removing existing configuration
  echo "$LINENO : running --enable --force (without removing existing config)"  >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin  --enable --force <<< n
  echo "$output" >&2
  [ "$status" -eq 0 ]
  sleep 10
  dump_runtime_nodes $LINENO "after enable"

  # Check the status of the system
  dump_runtime_nodes $LINENO "before count"
  # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED' " | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:2" >&2
  [ "$proxysql_cluster_count" -eq 2 ]
  
  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:2"  >&2
  [ "$proxysql_cluster_count" -eq 2 ]

  # Check proxysql-admin run status without --force option
  echo "$LINENO : running --disable"  >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin  --disable
  [ "$status" -eq 0 ]
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin  --enable <<< n
  echo "$output" >&2
  [ "$status" -eq 0 ]
  
  # Check proxysql-admin run status with following options
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin  --enable --update-cluster --force  <<< n
  echo "$output" >&2
  [ "$status" -eq 0 ]
  sleep 10
  dump_runtime_nodes $LINENO "after enable"
  
  # Check the status of the system
  dump_runtime_nodes $LINENO "before count"
  # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:2" >&2
  [ "$proxysql_cluster_count" -eq 2 ]
  
  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:2"  >&2
  [ "$proxysql_cluster_count" -eq 2 ]
}


@test "test for various parameter settings ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ parameters ]] && skip;

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable \
    --max-connections=111 \
    --node-check-interval=11200 \
    --max-transactions-behind=113 <<< 'n'
  echo "$output" >&2
  [ "$status" -eq 0 ]

  # Give ProxySQL some time to converge
  sleep 10

  local data
  data=$(proxysql_exec \
          "SELECT
            active,
            max_transactions_behind
          FROM
            runtime_mysql_galera_hostgroups
          WHERE
            writer_hostgroup =$WRITER_HOSTGROUP_ID" "--silent --skip-column-names")
  local active max_transactions_behind

  active=$(echo "$data" | cut -f1)
  max_transactions_behind=$(echo "$data" | cut -f2)

  echo "active:$active expected:1" >&2
  echo "max_transactions_behind:$max_transactions_behind expected:113" >&2
  [[ $active -eq 1 ]]
  [[ $max_transactions_behind -eq 113 ]]

  local report_interval
  report_interval=$(proxysql_exec \
                      "SELECT variable_value
                        FROM runtime_global_variables
                        WHERE
                          variable_name = 'mysql-monitor_galera_healthcheck_interval'" |
                    grep -v variable_value)
  echo "report_interval:$report_interval expected:11200" >&2
  [ "$report_interval" -eq 11200 ]

  # Reset healthcheck interval value
  proxysql_exec "SET mysql-monitor_galera_healthcheck_interval = 2000; load MYSQL VARIABLES to runtime;"
}


@test "test for --writers-are-readers ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ writers_are_readers_basic ]] && skip;

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]

  # -----------------------------------------------------------
  # Use default value for --writers-are-readers
  echo "$LINENO : proxysql-admin --enable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable <<< 'n'
  [ "$status" -eq 0 ]
  sleep 10
  dump_runtime_nodes $LINENO "after enable"

  # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:2" >&2
  [ "$proxysql_cluster_count" -eq 2 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:2"  >&2
  [ "$proxysql_cluster_count" -eq 2 ]


  # -----------------------------------------------------------
  # Now run with --writers-are-readers=yes
  echo "$LINENO : proxysql-admin --disable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]
  echo "$LINENO : proxysql-admin --enable --writers-are-readers=yes" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --writers-are-readers=yes <<< 'n'
  [ "$status" -eq 0 ]
  sleep 10
  dump_runtime_nodes $LINENO "after enable"

  # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:3" >&2
  [ "$proxysql_cluster_count" -eq 3 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:2"  >&2
  [ "$proxysql_cluster_count" -eq 2 ]


  # -----------------------------------------------------------
  # Now run with --writers-are-readers=no
  echo "$LINENO : proxysql-admin --disable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]
  echo "$LINENO : proxysql-admin --enable --writers-are-readers=no" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --writers-are-readers=no <<< 'n'
  [ "$status" -eq 0 ]
  sleep 10

  # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'  " | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:0" >&2
  [ "$proxysql_cluster_count" -eq 0 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:2"  >&2
  [ "$proxysql_cluster_count" -eq 2 ]


  # -----------------------------------------------------------
  # Use --writers-are-readers=backup
  echo "$LINENO : proxysql-admin --disable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]
  echo "$LINENO : proxysql-admin --enable --writers-are-readers=backup" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --writers-are-readers=backup <<< 'n'
  [ "$status" -eq 0 ]
  sleep 10

  # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:2" >&2
  [ "$proxysql_cluster_count" -eq 2 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:2"  >&2
  [ "$proxysql_cluster_count" -eq 2 ]

}


@test "test for --writers-are-readers with a read-only node ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ writes_are_readers_read_only ]] && skip;

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]

  # -----------------------------------------------------------
  # change node3 to be a read-only node
  echo "$LINENO : changing node3 to read-only" >&2
  mysql_exec "$HOST_IP" "$PORT_3" "SET global read_only=1"
  [ "$?" -eq 0 ]

  # -----------------------------------------------------------
  # Use default value for --writers-are-readers
  # This will fail because read-only nodes are not allowed in configurations
  # that use --writers-are-ready=backup (which is the default)
  echo "$LINENO : proxysql-admin --enable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable <<< 'n'
  [ "$status" -eq 1 ]
  sleep 10

  # -----------------------------------------------------------
  # Now run with --writers-are-readers=yes
  echo "$LINENO : proxysql-admin --disable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]
  echo "$LINENO : proxysql-admin --enable --writers-are-readers=yes" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --writers-are-readers=yes <<< 'n'
  echo "$output" >&2
  [ "$status" -eq 0 ]
  sleep 10

   # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:3" >&2
  [ "$proxysql_cluster_count" -eq 3 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:1"  >&2
  [ "$proxysql_cluster_count" -eq 1 ]


  # -----------------------------------------------------------
  # Now run with --writers-are-readers=no
  echo "$LINENO : proxysql-admin --disable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]
  echo "$LINENO : proxysql-admin --enable --writers-are-readers=no" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --writers-are-readers=no <<< 'n'
  [ "$status" -eq 0 ]
  sleep 10

   # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:1"  >&2
  [ "$proxysql_cluster_count" -eq 1 ]


  # -----------------------------------------------------------
  # Use --writers-are-readers=backup
  # This should fail because read-only nodes are not allowed when
  # --writers-are-readers=backup
  echo "$LINENO : proxysql-admin --disable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]
  echo "$LINENO : proxysql-admin --enable --writers-are-readers=backup" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --writers-are-readers=backup <<< 'n'
  [ "$status" -eq 1 ]
  sleep 10


  # -----------------------------------------------------------
  # revert node3 to be a read/write node
  echo "$LINENO : changing node3 back to read-only=0" >&2
  mysql_exec "$HOST_IP" "$PORT_3" "SET global read_only=0"
  [ "$?" -eq 0 ]

}


# Test loadbal
@test "test for --mode=loadbal ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ loadbal_basic ]] && skip;

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-admin --enable --mode=loadbal" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --mode=loadbal <<< 'n'
  [ "$status" -eq 0 ]
  sleep 10

   # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:3" >&2
  [ "$proxysql_cluster_count" -eq 3 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:0" >&2
  [ "$proxysql_cluster_count" -eq 0 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:0"  >&2
  [ "$proxysql_cluster_count" -eq 0 ]

  # Check values in mysql_galera_hostgroups
  local data
  data=$(proxysql_exec \
          "SELECT
            writer_hostgroup,
            backup_writer_hostgroup,
            reader_hostgroup,
            offline_hostgroup,
            active,
            max_writers,
            writer_is_also_reader,
            max_transactions_behind
          FROM
            mysql_galera_hostgroups
          WHERE
            writer_hostgroup =$WRITER_HOSTGROUP_ID" "--silent --skip-column-names")
  local writer_hg reader_hg offline_hg backup_writer_hg
  local active max_writers writer_is_also_reader max_transactions_behind
  writer_hg=$(echo "$data" | cut -f1)
  backup_writer_hg=$(echo "$data" | cut -f2)
  reader_hg=$(echo "$data" | cut -f3)
  offline_hg=$(echo "$data" | cut -f4)

  echo "writer_hg:$writer_hg expected:$WRITER_HOSTGROUP_ID" >&2
  echo "reader_hg:$reader_hg expected:$READER_HOSTGROUP_ID" >&2
  echo "backup_wrter_hg:$backup_writer_hg expected:$BACKUP_WRITER_HOSTGROUP_ID" >&2
  echo "offline_hg:$offline_hg expected:$OFFLINE_HOSTGROUP_ID" >&2
  [[ $writer_hg -eq $WRITER_HOSTGROUP_ID ]]
  [[ $backup_writer_hg -eq $BACKUP_WRITER_HOSTGROUP_ID ]]
  [[ $reader_hg -eq $READER_HOSTGROUP_ID ]]
  [[ $offline_hg -eq $OFFLINE_HOSTGROUP_ID ]]

  active=$(echo "$data" | cut -f5)
  max_writers=$(echo "$data" | cut -f6)
  writer_is_also_reader=$(echo "$data" | cut -f7)
  max_transactions_behind=$(echo "$data" | cut -f8)

  echo "active:$active expected:1" >&2
  echo "max_writers:$active expected:1000000" >&2
  echo "writer_is_also_reader:$active expected:0" >&2
  echo "max_transactions_behind:$active expected:100" >&2
  [[ $active -eq 1 ]]
  [[ $max_writers -eq 1000000 ]]
  [[ $writer_is_also_reader -eq 0 ]]
  [[ $max_transactions_behind -eq 100 ]]

}


# Test loadbal with a read-only node
@test "test for --mode=loadbal with a read-only node ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ loadbal_read_only ]] && skip;

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]

  # -----------------------------------------------------------
  # change node3 to be a read-only node
  echo "$LINENO : changing node3 to read-only" >&2
  mysql_exec "$HOST_IP" "$PORT_3" "SET global read_only=1"
  [ "$?" -eq 0 ]

  echo "$LINENO : proxysql-admin --enable --mode=loadbal" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --mode=loadbal <<< 'n'
  [ "$status" -eq 0 ]
  sleep 10

   # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:2" >&2
  [ "$proxysql_cluster_count" -eq 2 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:0"  >&2
  [ "$proxysql_cluster_count" -eq 0 ]


  # -----------------------------------------------------------
  # revert node3 to be a read/write node
  echo "$LINENO : changing node3 back to read-only=0" >&2
  mysql_exec "$HOST_IP" "$PORT_3" "SET global read_only=0"
  [ "$?" -eq 0 ]

}


# Test singlewrite with --write-node
@test "test for --write-node ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ singlewrite_write_node ]] && skip;

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]

  # -----------------------------------------------------------
  echo "$LINENO : proxysql-admin --enable --write-node=${HOST_IP}:${PORT_2}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --write-node=${HOST_IP}:${PORT_2} <<< 'n'
  [ "$status" -eq 0 ]
  sleep 10
  dump_runtime_nodes $LINENO "after write node"

  # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:2" >&2
  [ "$proxysql_cluster_count" -eq 2 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:2"  >&2
  [ "$proxysql_cluster_count" -eq 2 ]

  dump_runtime_nodes $LINENO "after write node"
  # Verify the weights on the nodes
  retrieve_writer_info $WRITER_HOSTGROUP_ID
  echo "write_weight[0]:${write_weight[0]}" >&2
  [ "${write_status[0]}" = 'ONLINE' ]
  [ "${write_weight[0]}" -eq 1000000 ]
  [ "${write_port[0]}" -eq $PORT_2 ]

  retrieve_writer_info $BACKUP_WRITER_HOSTGROUP_ID
  [ "${#write_host[@]}" -eq 2 ]
  [ "${write_weight[0]}" -eq 1000 ]
  [ "${write_weight[1]}" -eq 1000 ]

}

# Test singlewrite with --write-node is a read-only node when --writers-are-readers=yes
@test "test for --enable --write-node on a read-only node ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ singlewrite_read_only ]] && skip;

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]

  # -----------------------------------------------------------
  # change node3 to be a read-only node
  echo "$LINENO : changing node3 to read-only" >&2
  mysql_exec "$HOST_IP" "$PORT_3" "SET global read_only=1"
  [ "$?" -eq 0 ]

  # -----------------------------------------------------------
  # This should fail, since a write-node cannot be read-only
  echo "$LINENO : proxysql-admin --enable --writers-are-readers=yes --write-node=${HOST_IP}:${PORT_3}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --writers-are-readers=yes --write-node=${HOST_IP}:${PORT_3} <<< 'n'
  [ "$status" -eq 1 ]

  # -----------------------------------------------------------
  # This should pass, since --force option suppresses error
  echo "$LINENO : proxysql-admin --enable --writers-are-readers=yes --write-node=${HOST_IP}:${PORT_3} --force" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --writers-are-readers=yes --write-node=${HOST_IP}:${PORT_3} --force <<< 'n'
  echo "$output" | grep WARNING >&2
  [[ ${lines[4]} =~ ^WARNING.*The.specified.write.node.*is.read-only$ ]]
  [ "$status" -eq 0 ]
  # -----------------------------------------------------------
  # revert node3 to be a read/write node
  echo "$LINENO : changing node3 back to read-only=0" >&2
  mysql_exec "$HOST_IP" "$PORT_3" "SET global read_only=0"
  [ "$?" -eq 0 ]
}

# Test singlewrite with --write-node is a read-only node
@test "test for --write-node on a read-only node ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ singlewrite_read_only ]] && skip;

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]

  # -----------------------------------------------------------
  # change node3 to be a read-only node
  echo "$LINENO : changing node3 to read-only" >&2
  mysql_exec "$HOST_IP" "$PORT_3" "SET global read_only=1"
  [ "$?" -eq 0 ]

  # -----------------------------------------------------------
  # This should fail, since a write-node cannot be read-only
  echo "$LINENO : proxysql-admin --enable --write-node=${HOST_IP}:${PORT_2}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable  --write-node=${HOST_IP}:${PORT_2} <<< 'n'
  [ "$status" -eq 1 ]

  # -----------------------------------------------------------
  # revert node3 to be a read/write node
  echo "$LINENO : changing node3 back to read-only=0" >&2
  mysql_exec "$HOST_IP" "$PORT_3" "SET global read_only=0"
  [ "$?" -eq 0 ]
}


# Test --update-cluster
@test "test --update-cluster ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ update_cluster_basic ]] && skip;

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]

  # Stop node3
  # store startup values
  ps_row3=$(ps aux | grep "mysqld" | grep "port=$PORT_3")
  restart_cmd3=$(echo $ps_row3 | sed 's:^.* /:/:')
  restart_user3=$(echo $ps_row3 | awk '{ print $1 }')
  pxc_socket3=$(echo $restart_cmd3 | grep -o "\-\-socket=[^ ]* ")

  # shutdown node3
  echo "$LINENO Shutting down node : $HOST_IP:$PORT_3..." >&2
  run $PXC_BASEDIR/bin/mysqladmin $pxc_socket3 -u root shutdown
  [ "$status" -eq 0 ]

  # Startup proxysql
  # -----------------------------------------------------------
  echo "$LINENO : proxysql-admin --enable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable  <<< 'n'
  echo "$output" >& 2
  [ "$status" -eq 0 ]
  sleep 10

  # Check the status of the system
  # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:1"  >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # Start node3
  echo "$LINENO Starting node : $HOST_IP:$PORT_3..." >&2
  restart_server "$restart_cmd3" "$restart_user3"
  wait_for_server_start $pxc_socket3 3

  sleep 10

  dump_runtime_nodes "$LINENO" "after cluster update (runtime)"

  # Run --update-cluster
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --update-cluster
  echo "$LINENO : proxysql-admin --update-cluster" >&2
  echo "$output" >& 2
  [ "$status" -eq 0 ]

  sleep 10

  dump_runtime_nodes "$LINENO" "after cluster update (runtime)"

  # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:2" >&2
  [ "$proxysql_cluster_count" -eq 2 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:2"  >&2
  [ "$proxysql_cluster_count" -eq 2 ]

}

@test "run --update-cluster with read-only --write-node server ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ update_cluster_read_only_writer ]] && skip;

  # Run --update-cluster with read-only --write-node server
  echo "$LINENO : changing node2 to read-only" >&2
  mysql_exec "$HOST_IP" "$PORT_2" "SET global read_only=1"
  [ "$?" -eq 0 ]
  
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --update-cluster --write-node=$HOST_IP:$PORT_2
  echo "$LINENO : proxysql-admin --update-cluster --write-node=$HOST_IP:$PORT_2 " >&2
  echo "$output" >& 2
  [ "$status" -eq 1 ]

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --update-cluster --force --write-node=$HOST_IP:$PORT_2
  echo "$LINENO : proxysql-admin --update-cluster --write-node=$HOST_IP:$PORT_2 " >&2
  echo "$output" >& 2
  [ "$status" -eq 0 ]

  # revert node2 to be a read/write node
  echo "$LINENO : changing node2 back to read-only=0" >&2
  mysql_exec "$HOST_IP" "$PORT_2" "SET global read_only=0"
  [ "$?" -eq 0 ]
  
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  echo "$output" >& 2
  [ "$status" -eq 0 ]
}

# Test --enable --update-cluster
@test "test --enable --update-cluster ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ update_cluster_enable ]] && skip;

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  [ "$status" -eq 0 ]

  # Stop node3
  # store startup values
  ps_row3=$(ps aux | grep "mysqld" | grep "port=$PORT_3")
  restart_cmd3=$(echo $ps_row3 | sed 's:^.* /:/:')
  restart_user3=$(echo $ps_row3 | awk '{ print $1 }')
  pxc_socket3=$(echo $restart_cmd3 | grep -o "\-\-socket=[^ ]* ")

  # shutdown node3
  echo "$LINENO Shutting down node : $HOST_IP:$PORT_3..." >&2
  run $PXC_BASEDIR/bin/mysqladmin $pxc_socket3 -u root shutdown
  [ "$status" -eq 0 ]

  cluster_in_use=$(proxysql_exec "select count(*) from runtime_mysql_galera_hostgroups where writer_hostgroup = $WRITER_HOSTGROUP_ID")
  [[ $cluster_in_use -eq 0 ]]

  # Startup proxysql
  # -----------------------------------------------------------
  echo "$LINENO : proxysql-admin --enable --update-cluster" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --update-cluster <<< 'n'
  echo "$output" >& 2
  [ "$status" -eq 0 ]
  sleep 10

  # There should be an entry for this cluster
  cluster_in_use=$(proxysql_exec "select count(*) from runtime_mysql_galera_hostgroups where writer_hostgroup = $WRITER_HOSTGROUP_ID")
  [[ $cluster_in_use -eq 1 ]]

  # Check the status of the system
  # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:1"  >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # Start node3
  echo "$LINENO Starting node : $HOST_IP:$PORT_3..." >&2
  restart_server "$restart_cmd3" "$restart_user3"
  wait_for_server_start $pxc_socket3 3

  sleep 10

  # Run --update-cluster
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable --update-cluster
  echo "$LINENO : proxysql-admin --update-cluster" >&2
  echo "$output" >& 2
  [ "$status" -eq 0 ]

  sleep 10

  # There should be an entry for this cluster
  cluster_in_use=$(proxysql_exec "select count(*) from runtime_mysql_galera_hostgroups where writer_hostgroup = $WRITER_HOSTGROUP_ID")
  [[ $cluster_in_use -eq 1 ]]

  # writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $WRITER_HOSTGROUP_ID and status != 'SHUNNED'" | awk '{print $0}')
  echo "$LINENO : writer count:$proxysql_cluster_count expected:1" >&2
  [ "$proxysql_cluster_count" -eq 1 ]

  # reader count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $READER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : reader count:$proxysql_cluster_count expected:2" >&2
  [ "$proxysql_cluster_count" -eq 2 ]

  # backup writer count
  proxysql_cluster_count=$(proxysql_exec "select count(*) from runtime_mysql_servers where hostgroup_id = $BACKUP_WRITER_HOSTGROUP_ID " | awk '{print $0}')
  echo "$LINENO : backup writer count:$proxysql_cluster_count expected:2"  >&2
  [ "$proxysql_cluster_count" -eq 2 ]
  
}

# Test --enable with login-file
@test "test --enable with login-file ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ enable_login_file ]] && skip;

  local openssl_binary
  openssl_binary=$(find_openssl_binary "$LINENO" || true)
  if [[ -z ${openssl_binary} ]]; then
    skip "Cannot find an openssl ${REQUIRED_OPENSSL_VERSION}+ binary"
  fi

  if [[ $WSREP_CLUSTER_NAME == "cluster_one" ]]; then
    login_file="${SCRIPTDIR}/login-file.cnf"
    bad_login_file="${SCRIPTDIR}/bad-login-file.cnf"
  else
    login_file="${SCRIPTDIR}/login-file2.cnf"
    bad_login_file="${SCRIPTDIR}/bad-login-file2.cnf"
  fi

  # Disable proxysql-admin
  echo "$LINENO : proxysql-admin --disable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  echo "$output" >& 2
  [ "$status" -eq 0 ]


  # --------------------------------
  # Test that it works with a login file
  echo "$LINENO : proxysql-admin --enable --login-file=${login_file}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable \
          --login-file="${login_file}" --login-password=secret <<< 'n'
  echo "$output" >& 2
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-admin --disable --login-file=${login_file}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable \
          --login-file="${login_file}" --login-password=secret
  echo "$output" >& 2
  [ "$status" -eq 0 ]


  # --------------------------------
  # Test that it fails with a bad login file
  echo "$LINENO : proxysql-admin --enable --login-file=${bad_login_file}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable \
          --login-file="${bad_login_file}" --login-password=secret <<< 'n'
  echo "$output" >& 2
  [ "$status" -eq 1 ]


  # --------------------------------
  # Test that the CLI args override the login-file
  echo "$LINENO : proxysql-admin --enable --login-file=$bad_login_file with args" >&2
  run sudo PATH=$WORKDIR:$PATH \
      $WORKDIR/proxysql-admin --enable  \
      --login-file="${bad_login_file}" --login-password=secret <<< 'n' \
      --proxysql-username=admin --proxysql-password=admin --proxysql-hostname=localhost --proxysql-port=6032 \
      --cluster-username=admin --cluster-password=admin --cluster-hostname=localhost --cluster-port=$PORT_1 \
      --monitor-username=monitor --monitor-password=monitor \
      --cluster-app-username=${WSREP_CLUSTER_NAME} --cluster-app-password=passw0rd \
       <<< 'n'
  echo "$output" >& 2
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-admin --disable --login-file=$bad_login_file with args" >&2
  run sudo PATH=$WORKDIR:$PATH \
      $WORKDIR/proxysql-admin --disable \
      --login-file="${bad_login_file}" --login-password=secret <<< 'n' \
      --proxysql-username=admin --proxysql-password=admin --proxysql-hostname=localhost --proxysql-port=6032 \
      --cluster-username=admin --cluster-password=admin --cluster-hostname=localhost --cluster-port=$PORT_1 \
      --monitor-username=monitor --monitor-password=monitor \
      --cluster-app-username=${WSREP_CLUSTER_NAME} --cluster-app-password=passw0rd
  echo "$output" >& 2
  [ "$status" -eq 0 ]
}

# Server certificate verification for the connections made by the scripts
@test "test --cluster-ssl-ca and --proxysql-ssl-mode ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ client_ssl ]] && skip;

  # All the nodes of a test cluster use the certificates of the first node
  local cluster_ca="$PXC_BASEDIR/${WSREP_CLUSTER_NAME}1/ca.pem"
  # The defaults: a CA without a mode means VERIFY_CA (cluster), and a mode
  # without a CA uses $PROXYSQL_DATADIR/proxysql-ca.pem (local ProxySQL)
  local ssl_options=(--cluster-ssl-ca="$cluster_ca" --proxysql-ssl-mode=VERIFY_CA)
  # Both the mode and the CA set explicitly, for the cluster and ProxySQL
  local explicit_ssl_options=(--cluster-ssl-mode=VERIFY_CA --cluster-ssl-ca="$cluster_ca"
                              --proxysql-ssl-mode=VERIFY_CA --proxysql-ssl-ca="$PROXYSQL_DATADIR/proxysql-ca.pem")
  local tmp_dir unrelated_ca have_ssl

  tmp_dir=$(mktemp -d "$WORKDIR/client_ssl.XXXXXX")
  unrelated_ca=$(create_unrelated_ca "$tmp_dir")
  echo "$LINENO : cluster CA: $cluster_ca  unrelated CA: $unrelated_ca" >&2
  # The cluster CA file exists and can be read
  [ -r "$cluster_ca" ]
  # The unrelated CA was created
  [ -n "$unrelated_ca" ]

  # ProxySQL must accept SSL connections on the admin interface
  have_ssl=$(enable_proxysql_have_ssl)
  echo "$LINENO : previous mysql-have_ssl: $have_ssl" >&2
  # The previous mysql-have_ssl value was read (needed to restore it at the end)
  [ -n "$have_ssl" ]

  echo "$LINENO : proxysql-admin --disable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  echo "$output" >& 2
  # Start from a cluster that is not configured in ProxySQL
  [ "$status" -eq 0 ]

  # --------------------------------
  # A CA that did not sign the cluster certificates: fails before
  # anything is configured
  echo "$LINENO : proxysql-admin --enable --cluster-ssl-ca=<unrelated CA>" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable \
          --cluster-ssl-ca="$unrelated_ca" <<< 'n'
  echo "$output" >& 2
  # --enable fails
  [ "$status" -eq 1 ]
  # The mysql client refused the cluster certificate
  [[ "$output" =~ certificate.verify.failed ]]
  # The hint shows that the CA alone enabled VERIFY_CA
  [[ "$output" =~ Server.certificate.verification.is.enabled.\(VERIFY_CA\) ]]

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --is-enabled
  echo "$output" >& 2
  # Nothing was configured in ProxySQL by the failed --enable
  [ "$status" -ne 0 ]

  # --------------------------------
  # The right CAs: the operations succeed
  echo "$LINENO : proxysql-admin --enable ${ssl_options[*]}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable "${ssl_options[@]}" <<< 'n'
  echo "$output" >& 2
  # --enable works with the cluster CA and the ProxySQL CA from the datadir
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-admin --update-cluster ${ssl_options[*]}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --update-cluster "${ssl_options[@]}"
  echo "$output" >& 2
  # --update-cluster works with verification enabled
  [ "$status" -eq 0 ]
  # No node was skipped (--update-cluster exits with 0 even if it cannot connect to a node)
  [[ ! "$output" =~ ERROR ]]

  echo "$LINENO : proxysql-admin --syncusers --use-stdin-for-credentials ${explicit_ssl_options[*]}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --syncusers --use-stdin-for-credentials "${explicit_ssl_options[@]}"
  echo "$output" >& 2
  # The explicit modes and CAs work, also when the credentials are passed through stdin
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-admin --is-enabled ${ssl_options[*]}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --is-enabled "${ssl_options[@]}"
  echo "$output" >& 2
  # The cluster is configured in ProxySQL
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-status --proxysql-ssl-mode=VERIFY_CA" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-status --main --table=mysql_galera_hostgroups \
          --proxysql-ssl-mode=VERIFY_CA
  echo "$output" >& 2
  # proxysql-status works with the ProxySQL CA from the datadir
  [ "$status" -eq 0 ]

  # --------------------------------
  # A CA that did not sign the ProxySQL certificate
  echo "$LINENO : proxysql-admin --is-enabled --proxysql-ssl-ca=<unrelated CA>" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --is-enabled --proxysql-ssl-ca="$unrelated_ca"
  echo "$output" >& 2
  # proxysql-admin fails
  [ "$status" -eq 1 ]
  # The mysql client refused the ProxySQL certificate
  [[ "$output" =~ certificate.verify.failed ]]
  # The hint shows that the CA alone enabled VERIFY_CA
  [[ "$output" =~ Server.certificate.verification.is.enabled.\(VERIFY_CA\) ]]
  # The hint for ProxySQL also mentions its SSL settings
  [[ "$output" =~ ProxySQL.accepts.SSL.connections ]]

  echo "$LINENO : proxysql-status --proxysql-ssl-ca=<unrelated CA>" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-status --main --table=mysql_galera_hostgroups \
          --proxysql-ssl-ca="$unrelated_ca"
  echo "$output" >& 2
  # proxysql-status fails
  [ "$status" -eq 1 ]
  # The mysql client refused the ProxySQL certificate
  [[ "$output" =~ certificate.verify.failed ]]

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --is-enabled
  echo "$output" >& 2
  # The configuration was not changed by the failed connections
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-admin --disable ${ssl_options[*]}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable "${ssl_options[@]}"
  echo "$output" >& 2
  # --disable works with verification enabled
  [ "$status" -eq 0 ]

  restore_proxysql_have_ssl "$have_ssl"
  rm -rf "$tmp_dir"
}

# Server certificate verification with VERIFY_IDENTITY: the server
# certificates must also be issued for the host names that the scripts
# connect to (CLUSTER_HOSTNAME, the node addresses, PROXYSQL_HOSTNAME)
@test "test --cluster-ssl-mode=VERIFY_IDENTITY and --proxysql-ssl-mode=VERIFY_IDENTITY ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ client_ssl ]] && skip;

  local nodes=("$PORT_1" "$PORT_2" "$PORT_3")
  local tmp_dir test_ca have_ssl
  local identity_options

  # The test certificates must be readable by the servers, which run as the
  # owner of $WORKDIR (create_test_server_certs gives the files to that user)
  tmp_dir=$(mktemp -d "$WORKDIR/client_ssl_identity.XXXXXX")
  run create_test_server_certs "$tmp_dir"
  echo "$output" >&2
  # The test CA and the server certificates were created
  [ "$status" -eq 0 ]
  test_ca="$tmp_dir/ca.pem"
  identity_options=(--cluster-ssl-mode=VERIFY_IDENTITY --cluster-ssl-ca="$test_ca"
                    --proxysql-ssl-mode=VERIFY_IDENTITY --proxysql-ssl-ca="$test_ca")

  # ProxySQL must accept SSL connections on the admin interface
  have_ssl=$(enable_proxysql_have_ssl)
  echo "$LINENO : previous mysql-have_ssl: $have_ssl" >&2
  # The previous mysql-have_ssl value was read (needed to restore it at the end)
  [ -n "$have_ssl" ]

  echo "$LINENO : proxysql-admin --disable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  echo "$output" >& 2
  # Start from a cluster that is not configured in ProxySQL
  [ "$status" -eq 0 ]

  # --------------------------------
  # Certificates issued for the host names used: the operations succeed
  run install_pxc_test_certs "$tmp_dir" server "${nodes[@]}"
  echo "$output" >& 2
  # The nodes now use the test server certificate
  [ "$status" -eq 0 ]

  run install_proxysql_test_certs "$tmp_dir" server
  echo "$output" >& 2
  # ProxySQL now uses the test server certificate
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-admin --enable ${identity_options[*]}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable "${identity_options[@]}" <<< 'n'
  echo "$output" >& 2
  # --enable works with VERIFY_IDENTITY for both connections
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-admin --update-cluster ${identity_options[*]}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --update-cluster "${identity_options[@]}"
  echo "$output" >& 2
  # --update-cluster works (it also connects to the node addresses, e.g. 127.0.0.1)
  [ "$status" -eq 0 ]
  # No node was skipped (--update-cluster exits with 0 even if it cannot connect to a node)
  [[ ! "$output" =~ ERROR ]]

  echo "$LINENO : proxysql-admin --is-enabled ${identity_options[*]}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --is-enabled "${identity_options[@]}"
  echo "$output" >& 2
  # The cluster is configured in ProxySQL
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-status --proxysql-ssl-mode=VERIFY_IDENTITY" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-status --main --table=mysql_galera_hostgroups \
          --proxysql-ssl-mode=VERIFY_IDENTITY
  echo "$output" >& 2
  # proxysql-status works with VERIFY_IDENTITY (the datadir CA is now the test CA)
  [ "$status" -eq 0 ]

  # --------------------------------
  # A ProxySQL certificate signed by the right CA, but issued for another host name
  run install_proxysql_test_certs "$tmp_dir" wrong-host
  echo "$output" >& 2
  # ProxySQL now uses the wrong-host certificate
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-admin --is-enabled ${identity_options[*]} (wrong host name)" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --is-enabled "${identity_options[@]}"
  echo "$output" >& 2
  # proxysql-admin fails
  [ "$status" -eq 1 ]
  # The mysql client refused the ProxySQL certificate
  [[ "$output" =~ certificate.verify.failed ]]
  # The hint mentions the host name check
  [[ "$output" =~ issued.for.the.hostname.used.for.the.connection ]]

  echo "$LINENO : proxysql-admin --is-enabled --proxysql-ssl-mode=VERIFY_CA (wrong host name)" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --is-enabled \
          --proxysql-ssl-mode=VERIFY_CA --proxysql-ssl-ca="$test_ca"
  echo "$output" >& 2
  # VERIFY_CA does not check the host name, so the same certificate is accepted
  [ "$status" -eq 0 ]

  run install_proxysql_test_certs "$tmp_dir" server
  echo "$output" >& 2
  # ProxySQL uses the right test server certificate again
  [ "$status" -eq 0 ]

  # --------------------------------
  # Node certificates signed by the right CA, but issued for another host name
  echo "$LINENO : proxysql-admin --disable ${identity_options[*]}" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable "${identity_options[@]}"
  echo "$output" >& 2
  # --disable works with VERIFY_IDENTITY
  [ "$status" -eq 0 ]

  run install_pxc_test_certs "$tmp_dir" wrong-host "${nodes[@]}"
  echo "$output" >& 2
  # The nodes now use the wrong-host certificate
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-admin --enable ${identity_options[*]} (wrong host name)" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable "${identity_options[@]}" <<< 'n'
  echo "$output" >& 2
  # --enable fails
  [ "$status" -eq 1 ]
  # The mysql client refused the node certificate
  [[ "$output" =~ certificate.verify.failed ]]
  # The hint mentions the host name check
  [[ "$output" =~ issued.for.the.hostname.used.for.the.connection ]]

  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --is-enabled
  echo "$output" >& 2
  # Nothing was configured in ProxySQL by the failed --enable
  [ "$status" -ne 0 ]

  echo "$LINENO : proxysql-admin --enable --cluster-ssl-mode=VERIFY_CA (wrong host name)" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --enable \
          --cluster-ssl-mode=VERIFY_CA --cluster-ssl-ca="$test_ca" \
          --proxysql-ssl-mode=VERIFY_IDENTITY --proxysql-ssl-ca="$test_ca" <<< 'n'
  echo "$output" >& 2
  # VERIFY_CA does not check the host name, so the same certificates are accepted
  [ "$status" -eq 0 ]

  echo "$LINENO : proxysql-admin --disable" >&2
  run sudo PATH=$WORKDIR:$PATH $WORKDIR/proxysql-admin --disable
  echo "$output" >& 2
  # --disable works
  [ "$status" -eq 0 ]

  # --------------------------------
  run restore_test_server_certs
  echo "$output" >& 2
  # The nodes and ProxySQL use their original certificates again
  [ "$status" -eq 0 ]
  # The test certificate directory was removed
  [ ! -d "$tmp_dir" ]

  restore_proxysql_have_ssl "$have_ssl"
}

# Test proxysql-login-file
@test "test proxysql-login-file ($WSREP_CLUSTER_NAME)" {
  [[ -n $TEST_NAME && ! $TEST_NAME =~ proxysql_login_file ]] && skip;

  local openssl_binary
  openssl_binary=$(find_openssl_binary "$LINENO" || true)
  if [[ -z ${openssl_binary} ]]; then
    skip "Cannot find an openssl ${REQUIRED_OPENSSL_VERSION}+ binary"
  fi

  # Create some test data
  data=$(echo -e "hello world\nI am here")

  enc_data=$($WORKDIR/proxysql-login-file --in <(echo -e "$data") --password=secret)
  unenc_data=$($WORKDIR/proxysql-login-file --in <(echo -e "$enc_data") --password=secret --decrypt)
  [[ "$data" == "$unenc_data" ]]

  enc_data=$($WORKDIR/proxysql-login-file --in <(echo -e "$data") --password-file=<(echo secret))
  unenc_data=$($WORKDIR/proxysql-login-file --in <(echo -e "$enc_data") --password-file=<(echo secret) --decrypt)
  [[ "$data" == "$unenc_data" ]]
}
