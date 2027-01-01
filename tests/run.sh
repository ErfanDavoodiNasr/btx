#!/usr/bin/env bash
# Minimal hermetic test runner for btx (Bash 3.2+ compatible).
# Usage: tests/run.sh [filter]
set -euo pipefail

TESTS_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$TESTS_DIR/.." && pwd)
BTX=${BTX:-"$REPO_ROOT/btx"}
FILTER=${1:-}
export REPO_ROOT BTX

PASS=0
FAIL=0
SKIP=0

assert_eq() {
  local desc=$1 expected=$2 actual=$3
  if [ "$expected" = "$actual" ]; then
    PASS=$((PASS + 1))
    printf '  PASS %s\n' "$desc"
  else
    FAIL=$((FAIL + 1))
    printf '  FAIL %s (expected=%s actual=%s)\n' "$desc" "$expected" "$actual"
  fi
}

assert_ok() {
  local desc=$1
  shift
  if "$@"; then
    PASS=$((PASS + 1))
    printf '  PASS %s\n' "$desc"
  else
    FAIL=$((FAIL + 1))
    printf '  FAIL %s\n' "$desc"
  fi
}

assert_fail() {
  local desc=$1
  shift
  if "$@"; then
    FAIL=$((FAIL + 1))
    printf '  FAIL %s (expected failure)\n' "$desc"
  else
    PASS=$((PASS + 1))
    printf '  PASS %s\n' "$desc"
  fi
}

assert_contains() {
  local desc=$1 file=$2 needle=$3
  if grep -Fq -- "$needle" "$file" 2>/dev/null; then
    PASS=$((PASS + 1))
    printf '  PASS %s\n' "$desc"
  else
    FAIL=$((FAIL + 1))
    printf '  FAIL %s (missing %s in %s)\n' "$desc" "$needle" "$file"
  fi
}

assert_not_contains() {
  local desc=$1 file=$2 needle=$3
  if grep -Fq -- "$needle" "$file" 2>/dev/null; then
    FAIL=$((FAIL + 1))
    printf '  FAIL %s (unexpected %s)\n' "$desc" "$needle"
  else
    PASS=$((PASS + 1))
    printf '  PASS %s\n' "$desc"
  fi
}

make_fake_bin() {
  local bin=$1
  mkdir -p "$bin"
  cat > "$bin/mvn" <<'EOF'
#!/usr/bin/env bash
set -e
mkdir -p target
proj=$(basename "$PWD")
: "${BTX_FAKE_JAR_NAME:=${proj}-1.0.jar}"
printf 'content-%s\n' "$proj" > "target/$BTX_FAKE_JAR_NAME"
{
  printf 'CWD=%s\n' "$PWD"
  printf 'ARGV\n'
  printf '%s\n' "$@"
} >> .btx-mvn-argv
for a in "$@"; do
  case "$a" in
    -Dmdep.outputFile=*) printf 'fake-dependency.jar\n' > "${a#*=}" ;;
  esac
done
exit "${BTX_MVN_EXIT:-0}"
EOF
  chmod +x "$bin/mvn"

  cat > "$bin/java" <<'EOF'
#!/usr/bin/env bash
{
  printf 'ARGV\n'
  printf '%s\n' "$@"
} > .btx-java-argv
exit "${BTX_JAVA_EXIT:-0}"
EOF
  chmod +x "$bin/java"

  cat > "$bin/tar" <<'EOF'
#!/usr/bin/env bash
{
  printf 'ARGV\n'
  printf '%s\n' "$@"
} > .btx-tar-argv
dest=""
prev=""
for a in "$@"; do
  case "$prev" in
    -cf|-czf) dest=$a ;;
  esac
  prev=$a
done
[ -n "$dest" ] && : > "$dest"
exit "${BTX_TAR_EXIT:-0}"
EOF
  chmod +x "$bin/tar"

  cat > "$bin/zip" <<'EOF'
#!/usr/bin/env bash
{
  printf 'ARGV\n'
  printf '%s\n' "$@"
} > .btx-zip-argv
dest=""
for a in "$@"; do
  case "$a" in
    -*|--) continue ;;
    *) dest=$a; break ;;
  esac
done
[ -n "$dest" ] && : > "$dest"
exit "${BTX_ZIP_EXIT:-0}"
EOF
  chmod +x "$bin/zip"

  cat > "$bin/rar" <<'EOF'
#!/usr/bin/env bash
{
  printf 'ARGV\n'
  printf '%s\n' "$@"
} > .btx-rar-argv
dest=""
seen_a=0
for a in "$@"; do
  if [ "$seen_a" -eq 0 ]; then
    [ "$a" = "a" ] && seen_a=1
    continue
  fi
  case "$a" in
    -*|--) continue ;;
    *) dest=$a; break ;;
  esac
done
[ -n "$dest" ] && : > "$dest"
exit "${BTX_RAR_EXIT:-0}"
EOF
  chmod +x "$bin/rar"
}

setup_ws() {
  ROOT=$(mktemp -d "${TMPDIR:-/tmp}/btx-test.XXXXXX")
  export ROOT
  make_fake_bin "$ROOT/bin"
  export PATH="$ROOT/bin:$PATH"
  cd "$ROOT"
  unset BTX_FAKE_JAR_NAME BTX_MVN_EXIT BTX_JAVA_EXIT BTX_TAR_EXIT BTX_ZIP_EXIT BTX_RAR_EXIT || true
  unset BTX_MVN BTX_JAVA BTX_TAR BTX_ZIP BTX_RAR BTX_INSTALL_DIR BTX_BASE_URL BTX_VERSION BTX_REF BTX_NO_RESTART || true
  unset BTX_UPDATE_FIXTURE BTX_UPDATE_RESULT BTX_UPDATE_CURL_ARGS BTX_UPDATE_CURL_FAIL || true
}

teardown_ws() {
  cd / || true
  [ -n "${ROOT:-}" ] && rm -rf "$ROOT"
  ROOT=
}

run_case() {
  local name=$1
  local fn=$2
  if [ -n "$FILTER" ] && ! printf '%s' "$name" | grep -Fq "$FILTER"; then
    SKIP=$((SKIP + 1))
    return 0
  fi
  printf '\n== %s ==\n' "$name"
  setup_ws
  set +e
  "$fn"
  set -e
  teardown_ws
}

test_help_and_version() {
  assert_ok "help exits 0" "$BTX" --help
  assert_ok "version exits 0" "$BTX" --version
  "$BTX" --version > "$ROOT/version.out"
  assert_contains "version text" "$ROOT/version.out" "btx "
  assert_fail "unknown command" "$BTX" nope
  assert_fail "unknown flag" "$BTX" build --nope
  "$BTX" --help > "$ROOT/help.out"
  assert_contains "help lists update" "$ROOT/help.out" "update"
  assert_contains "help lists remove" "$ROOT/help.out" "remove"
}

test_maven_argv_build() {
  mkdir -p proj && echo '<project/>' > proj/pom.xml
  (cd proj && "$BTX" build -st)
  assert_contains "clean" proj/.btx-mvn-argv "clean"
  assert_contains "package" proj/.btx-mvn-argv "package"
  assert_contains "skipTests" proj/.btx-mvn-argv "-DskipTests"
}

test_maven_argv_goals() {
  mkdir -p proj && echo '<project/>' > proj/pom.xml
  (cd proj && "$BTX" test)
  assert_contains "test goal" proj/.btx-mvn-argv "test"
  (cd proj && "$BTX" clean)
  assert_contains "clean goal" proj/.btx-mvn-argv "clean"
  (cd proj && "$BTX" install -st)
  assert_contains "install goal" proj/.btx-mvn-argv "install"
}

test_skip_tests_rejected() {
  mkdir -p proj && echo '<project/>' > proj/pom.xml
  assert_fail "skip on test" bash -c "cd proj && \"$BTX\" test -st"
  assert_fail "skip on clean" bash -c "cd proj && \"$BTX\" clean -st"
}

test_jobs_validation() {
  assert_fail "jobs without group" "$BTX" build -j 2
  assert_fail "jobs 0" "$BTX" build -g -j 0
  assert_fail "jobs abc" "$BTX" build -g -j abc
  assert_fail "jobs 08" "$BTX" build -g -j 08
}

test_run_argv_forwarding() {
  mkdir -p proj && echo '<project/>' > proj/pom.xml
  (cd proj && "$BTX" run -st -- "--name=hello world" 'value;$HOME' '*' '-Dfoo=bar')
  assert_contains "java -jar" proj/.btx-java-argv "-jar"
  assert_ok "hello world one arg" grep -Fxq -- "--name=hello world" proj/.btx-java-argv
  assert_ok "dollar literal" grep -Fxq -- 'value;$HOME' proj/.btx-java-argv
  assert_ok "star literal" grep -Fxq -- '*' proj/.btx-java-argv
  assert_ok "dash D literal" grep -Fxq -- '-Dfoo=bar' proj/.btx-java-argv
}

test_run_selected_main_source() {
  mkdir -p "module with spaces/src/main/java/com/example"
  echo '<project/>' > "module with spaces/pom.xml"
  cat > "module with spaces/src/main/java/com/example/Main.java" <<'JAVA'
package com.example;
public class Main { public static void main(String[] args) {} }
JAVA
  "$BTX" run -st --main "module with spaces/src/main/java/com/example/Main.java" -- "hello from selected main"
  assert_contains "selected source build" "module with spaces/.btx-mvn-argv" "package"
  assert_contains "selected start class" "module with spaces/.btx-mvn-argv" "-Dstart-class=com.example.Main"
  assert_contains "dependency classpath goal" "module with spaces/.btx-mvn-argv" "dependency:build-classpath"
  assert_contains "java classpath launch" "module with spaces/.btx-java-argv" "-cp"
  assert_contains "selected Java class" "module with spaces/.btx-java-argv" "com.example.Main"
  assert_ok "selected main app arg" grep -Fxq -- "hello from selected main" "module with spaces/.btx-java-argv"
}

test_run_selected_main_without_args() {
  mkdir -p plain/src/main/java
  echo '<project/>' > plain/pom.xml
  cat > plain/src/main/java/Main.java <<'JAVA'
public class Main { public static void main(String[] args) {} }
JAVA
  "$BTX" run --main plain/src/main/java/Main.java
  assert_contains "default package class selected" plain/.btx-java-argv "Main"
  assert_fail "selected main has no forwarded args" grep -Fq -- "hello from selected main" plain/.btx-java-argv
}

test_run_selected_main_in_reactor() {
  mkdir -p reactor/app/src/main/java/demo
  cat > reactor/pom.xml <<'POM'
<project><modules><module>app</module></modules></project>
POM
  echo '<project/>' > reactor/app/pom.xml
  cat > reactor/app/src/main/java/demo/App.java <<'JAVA'
package demo;
public class App { public static void main(String[] args) {} }
JAVA
  "$BTX" run -st --main reactor/app/src/main/java/demo/App.java
  assert_contains "reactor root selected" reactor/.btx-mvn-argv "reactor/pom.xml"
  assert_contains "reactor module selected" reactor/.btx-mvn-argv "app"
  assert_contains "reactor dependencies included" reactor/.btx-mvn-argv "-am"
  module_classes=$(cd reactor/app && pwd -P)/target/classes
  assert_ok "reactor module classes used" grep -Fq -- "$module_classes" reactor/.btx-java-argv
}

test_run_main_source_validation() {
  assert_fail "missing Java source" "$BTX" run --main missing/src/main/java/Main.java
  mkdir -p proj && echo '<project/>' > proj/pom.xml
  assert_fail "main option only for run" bash -c "cd proj && \"$BTX\" build --main App.java"
  assert_fail "main target-dir conflict" "$BTX" run --main missing.java -t classes
}

test_spring_boot_no_args() {
  mkdir -p boot
  cat > boot/pom.xml <<'POM'
<project>
  <parent>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-parent</artifactId>
    <version>3.0.0</version>
  </parent>
</project>
POM
  (cd boot && "$BTX" run -st)
  assert_contains "spring-boot:run" boot/.btx-mvn-argv "spring-boot:run"
  assert_fail "no java argv file" test -f boot/.btx-java-argv
}

test_spring_boot_multiple_main_fallback() {
  mkdir -p boot/src/main/java/com/example
  cat > boot/pom.xml <<'POM'
<project>
  <parent>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-parent</artifactId>
    <version>3.0.0</version>
  </parent>
</project>
POM
  cat > boot/src/main/java/com/example/First.java <<'JAVA'
package com.example;
public class First { public static void main(String[] args) {} }
JAVA
  cat > boot/src/main/java/com/example/Second.java <<'JAVA'
package com.example;
public class Second { public static void main(String[] args) {} }
JAVA
  (cd boot && "$BTX" run -st)
  assert_contains "multiple mains package project" boot/.btx-mvn-argv "package"
  assert_not_contains "multiple mains skip spring-boot:run" boot/.btx-mvn-argv "spring-boot:run"
  assert_contains "multiple mains run JAR" boot/.btx-java-argv "-jar"
}

test_spring_boot_with_args() {
  mkdir -p boot
  cat > boot/pom.xml <<'POM'
<project>
  <parent>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-parent</artifactId>
    <version>3.0.0</version>
  </parent>
</project>
POM
  (cd boot && "$BTX" run -st -- "--server.port=8080")
  assert_contains "package" boot/.btx-mvn-argv "package"
  assert_ok "java used" test -f boot/.btx-java-argv
  assert_ok "port exact" grep -Fxq -- "--server.port=8080" boot/.btx-java-argv
}

test_run_port_override() {
  mkdir -p boot/src/main/resources
  cat > boot/pom.xml <<'POM'
<project>
  <parent>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-parent</artifactId>
    <version>3.0.0</version>
  </parent>
</project>
POM
  printf 'server.port=8080\n' > boot/src/main/resources/application.properties
  (cd boot && "$BTX" run -st --port 1010)
  assert_contains "port override packages app" boot/.btx-mvn-argv "package"
  assert_not_contains "port override skips spring-boot:run" boot/.btx-mvn-argv "spring-boot:run"
  assert_ok "port override runs jar" grep -Fxq -- "-jar" boot/.btx-java-argv
  assert_ok "port override forwarded exactly" grep -Fxq -- "--server.port=1010" boot/.btx-java-argv
  assert_ok "config file remains unchanged" grep -Fxq -- "server.port=8080" boot/src/main/resources/application.properties
}

test_run_port_short_and_app_args() {
  mkdir -p boot
  cat > boot/pom.xml <<'POM'
<project>
  <parent>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-parent</artifactId>
    <version>3.0.0</version>
  </parent>
</project>
POM
  (cd boot && "$BTX" run -st -p 1011 -- --spring.profiles.active=dev)
  assert_ok "short port option forwarded" grep -Fxq -- "--server.port=1011" boot/.btx-java-argv
  assert_ok "other app args preserved" grep -Fxq -- "--spring.profiles.active=dev" boot/.btx-java-argv
}

test_run_port_equals_form() {
  mkdir -p boot
  cat > boot/pom.xml <<'POM'
<project>
  <parent>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-parent</artifactId>
    <version>3.0.0</version>
  </parent>
</project>
POM
  (cd boot && "$BTX" run -st --port=65535)
  assert_ok "equals port form accepts max port" grep -Fxq -- "--server.port=65535" boot/.btx-java-argv
}

test_run_port_selected_main() {
  mkdir -p boot/src/main/java/com/example
  cat > boot/pom.xml <<'POM'
<project>
  <parent>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-parent</artifactId>
    <version>3.0.0</version>
  </parent>
</project>
POM
  cat > boot/src/main/java/com/example/Main.java <<'JAVA'
package com.example;
public class Main { public static void main(String[] args) {} }
JAVA
  (cd boot && "$BTX" run --main src/main/java/com/example/Main.java -p 1012 -- --profile=dev)
  assert_ok "selected main port forwarded" grep -Fxq -- "--server.port=1012" boot/.btx-java-argv
  assert_ok "selected main still receives app args" grep -Fxq -- "--profile=dev" boot/.btx-java-argv
  assert_ok "selected main class remains selected" grep -Fxq -- "com.example.Main" boot/.btx-java-argv
}

test_run_port_validation() {
  mkdir -p proj && echo '<project/>' > proj/pom.xml
  assert_fail "short port requires a value" bash -c "cd proj && \"$BTX\" run -p"
  assert_fail "long port requires a value" bash -c "cd proj && \"$BTX\" run --port"
  assert_fail "port rejects non-numeric values" bash -c "cd proj && \"$BTX\" run --port abc"
  assert_fail "port rejects zero" bash -c "cd proj && \"$BTX\" run --port 0"
  assert_fail "port rejects values above 65535" bash -c "cd proj && \"$BTX\" run --port 65536"
  assert_fail "port rejects signed values" bash -c "cd proj && \"$BTX\" run --port +80"
  assert_fail "port option cannot be repeated" bash -c "cd proj && \"$BTX\" run --port 8080 -p 9090"
  assert_fail "port is restricted to run" bash -c "cd proj && \"$BTX\" build --port 8080"
  assert_fail "port conflicts with application port argument" bash -c "cd proj && \"$BTX\" run --port 8080 -- --server.port=9090"
  assert_fail "port is not allowed in group mode" bash -c "cd proj && \"$BTX\" run -g --port 8080"
}

test_spring_boot_comment() {
  mkdir -p boot
  cat > boot/pom.xml <<'POM'
<project>
  <!-- spring-boot-maven-plugin only in a comment -->
  <artifactId>plain</artifactId>
</project>
POM
  (cd boot && "$BTX" run -st)
  assert_contains "package" boot/.btx-mvn-argv "package"
  assert_not_contains "not spring-boot:run" boot/.btx-mvn-argv "spring-boot:run"
}

test_ambiguous_jars() {
  mkdir -p proj/target out
  echo '<project/>' > proj/pom.xml
  echo a > proj/target/app-1.0.jar
  echo b > proj/target/other-1.0.jar
  # Do not let fake mvn create an extra primary JAR.
  cat > "$ROOT/bin/mvn" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
  chmod +x "$ROOT/bin/mvn"
  assert_fail "ambiguous jars" bash -c "cd proj && \"$BTX\" build -o ../out"
}

test_auxiliary_only() {
  mkdir -p proj/target out
  echo '<project/>' > proj/pom.xml
  echo a > proj/target/app-1.0-sources.jar
  echo b > proj/target/app-1.0-tests.jar
  cat > "$ROOT/bin/mvn" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
  chmod +x "$ROOT/bin/mvn"
  assert_fail "auxiliary only" bash -c "cd proj && \"$BTX\" build -o ../out"
}

test_group_collision() {
  mkdir -p a b out
  echo '<project/>' > a/pom.xml
  echo '<project/>' > b/pom.xml
  export BTX_FAKE_JAR_NAME=service.jar
  assert_fail "group collision" "$BTX" build -g a b -o out -st
}

test_group_dedup() {
  mkdir -p dup/sub
  echo '<project/>' > dup/pom.xml
  echo '<project/>' > dup/sub/pom.xml
  : > "$ROOT/runs.txt"
  cat > "$ROOT/bin/mvn" <<EOF
#!/usr/bin/env bash
echo "\$PWD" >> "$ROOT/runs.txt"
mkdir -p target
echo x > target/a.jar
exit 0
EOF
  chmod +x "$ROOT/bin/mvn"
  "$BTX" build -g dup dup/sub -st
  count=$(wc -l < "$ROOT/runs.txt" | tr -d ' ')
  assert_eq "each project once" "2" "$count"
}

test_group_partial() {
  mkdir -p ok1 fail ok2
  echo '<project/>' > ok1/pom.xml
  echo '<project/>' > fail/pom.xml
  echo '<project/>' > ok2/pom.xml
  cat > "$ROOT/bin/mvn" <<'EOF'
#!/usr/bin/env bash
case $(basename "$PWD") in
  fail) exit 1 ;;
  *) mkdir -p target; echo x > target/a.jar; exit 0 ;;
esac
EOF
  chmod +x "$ROOT/bin/mvn"
  assert_fail "partial failure" "$BTX" build -g ok1 fail ok2 -st
}

test_parallel() {
  mkdir -p slow fast mid
  echo '<project/>' > slow/pom.xml
  echo '<project/>' > mid/pom.xml
  echo '<project/>' > fast/pom.xml
  cat > "$ROOT/bin/mvn" <<EOF
#!/usr/bin/env bash
name=\$(basename "\$PWD")
echo "START \$name \$(date +%s)" >> "$ROOT/order.txt"
case "\$name" in
  slow) sleep 3 ;;
  mid) sleep 1 ;;
  fast) sleep 0 ;;
esac
mkdir -p target
echo ok > "target/\${name}.jar"
echo "END \$name \$(date +%s)" >> "$ROOT/order.txt"
exit 0
EOF
  chmod +x "$ROOT/bin/mvn"
  : > "$ROOT/order.txt"
  start=$(date +%s)
  "$BTX" build -g slow fast mid -j 2 -st
  end=$(date +%s)
  elapsed=$((end - start))
  count=$(grep -c '^END ' "$ROOT/order.txt" | tr -d ' ')
  assert_eq "all three ran" "3" "$count"
  # Correctness: with wait-any, mid should START before slow ENDS (slot freed by fast).
  slow_end=$(awk '/^END slow /{print $3; exit}' "$ROOT/order.txt")
  mid_start=$(awk '/^START mid /{print $3; exit}' "$ROOT/order.txt")
  if [ -n "$slow_end" ] && [ -n "$mid_start" ] && [ "$mid_start" -le "$slow_end" ]; then
    PASS=$((PASS + 1))
    printf '  PASS mid started before slow finished (wait-any) elapsed=%ss\n' "$elapsed"
  else
    FAIL=$((FAIL + 1))
    printf '  FAIL mid did not overlap slow (mid_start=%s slow_end=%s)\n' "$mid_start" "$slow_end"
    cat "$ROOT/order.txt"
  fi
}

test_weird_paths() {
  mkdir -p "proj with spaces" "out dir" -- "--dashproj"
  echo '<project/>' > "proj with spaces/pom.xml"
  echo '<project/>' > "--dashproj/pom.xml"
  (cd "proj with spaces" && "$BTX" build -o "../out dir" -st)
  assert_ok "jar in spaced out" bash -c 'ls "out dir"/*.jar >/dev/null'
  assert_ok "dash project" "$BTX" build -g -st -- "./--dashproj"
}

test_injection() {
  mkdir -p '$(touch pwned)'
  echo '<project/>' > '$(touch pwned)/pom.xml'
  (cd '$(touch pwned)' && "$BTX" build -st)
  assert_fail "no pwned file" test -e pwned
  assert_ok "mvn ran" test -f '$(touch pwned)/.btx-mvn-argv'
}

test_archives() {
  mkdir -p proj
  echo '<project/>' > proj/pom.xml
  (cd proj && "$BTX" build --tar -st)
  assert_ok "tar" bash -c 'ls proj/target/*.tar >/dev/null'
  (cd proj && "$BTX" build --tar-gz -st)
  assert_ok "tar.gz" bash -c 'ls proj/target/*.tar.gz >/dev/null'
  (cd proj && "$BTX" build --zip -st)
  assert_ok "zip" bash -c 'ls proj/target/*.zip >/dev/null'
  (cd proj && "$BTX" build --rar -st)
  assert_ok "rar" bash -c 'ls proj/target/*.rar >/dev/null'
  assert_fail "two formats" bash -c "cd proj && \"$BTX\" build --tar --zip -st"
}

test_archive_fail() {
  mkdir -p proj
  echo '<project/>' > proj/pom.xml
  export BTX_TAR_EXIT=1
  assert_fail "tar fail" bash -c "cd proj && \"$BTX\" build --tar -st"
}

test_doctor() {
  assert_ok "doctor" "$BTX" doctor
}

test_installer() {
  export HOME="$ROOT/home"
  mkdir -p "$HOME"
  export CI=1 BTX_NO_RESTART=1
  export BTX_INSTALL_DIR="$HOME/.local/bin"
  export SHELL=/bin/bash
  port=8765
  # pick a free-ish port
  port=$((8700 + RANDOM % 200))
  if ! command -v python3 >/dev/null 2>&1; then
    printf '  SKIP no python3\n'
    SKIP=$((SKIP + 1))
    return 0
  fi
  python3 -m http.server "$port" --bind 127.0.0.1 --directory "$REPO_ROOT" >/dev/null 2>&1 &
  http_pid=$!
  sleep 1
  export BTX_BASE_URL="http://127.0.0.1:$port"
  bash "$REPO_ROOT/install.sh"
  bash "$REPO_ROOT/install.sh"
  bash "$REPO_ROOT/install.sh"
  assert_ok "installed" test -x "$BTX_INSTALL_DIR/btx"
  starts=$(grep -c '# >>> btx >>>' "$HOME/.bashrc" || true)
  assert_eq "one managed block" "1" "$starts"
  assert_contains "managed PATH export" "$HOME/.bashrc" 'export PATH='
  assert_contains "literal PATH expansion" "$HOME/.bashrc" ':"$PATH"'
  assert_contains "managed Bash completion" "$HOME/.bashrc" '.bash_completion.d/btx'
  assert_ok "version" "$BTX_INSTALL_DIR/btx" --version
  bash "$REPO_ROOT/install.sh" --uninstall
  assert_fail "removed binary" test -e "$BTX_INSTALL_DIR/btx"
  assert_fail "removed block" grep -Fq '# >>> btx >>>' "$HOME/.bashrc"
  kill "$http_pid" 2>/dev/null || true
  wait "$http_pid" 2>/dev/null || true
}

prepare_update_fixture() {
  cat > "$ROOT/fake-installer.sh" <<'EOF'
#!/usr/bin/env bash
{
  printf 'BTX_INSTALL_DIR=%s\n' "${BTX_INSTALL_DIR:-<unset>}"
  printf 'BTX_VERSION=%s\n' "${BTX_VERSION:-<unset>}"
  printf 'BTX_REF=%s\n' "${BTX_REF:-<unset>}"
  printf 'CI=%s\n' "${CI:-<unset>}"
  printf 'BTX_NO_RESTART=%s\n' "${BTX_NO_RESTART:-<unset>}"
  printf 'ARG_COUNT=%s\n' "$#"
} > "$BTX_UPDATE_RESULT"
EOF
  cat > "$ROOT/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$BTX_UPDATE_CURL_ARGS"
if [ "${BTX_UPDATE_CURL_FAIL:-0}" -eq 1 ]; then
  exit 22
fi
out=
while [ $# -gt 0 ]; do
  if [ "$1" = "-o" ]; then
    shift
    out=$1
  fi
  shift
done
[ -n "$out" ] || exit 2
cp "$BTX_UPDATE_FIXTURE" "$out"
EOF
  chmod +x "$ROOT/bin/curl"
  export BTX_UPDATE_FIXTURE="$ROOT/fake-installer.sh"
  export BTX_UPDATE_RESULT="$ROOT/update-result"
  export BTX_UPDATE_CURL_ARGS="$ROOT/curl-args"
}

test_update_latest_release() {
  export HOME="$ROOT/update home"
  update_tmp="$ROOT/update temp"
  mkdir -p "$HOME" "$update_tmp"
  prepare_update_fixture
  unset BTX_INSTALL_DIR BTX_BASE_URL
  export BTX_VERSION=v0.0.1 BTX_REF=old-branch
  TMPDIR="$update_tmp" "$BTX" update
  assert_contains "update downloads official installer" "$ROOT/curl-args" "https://raw.githubusercontent.com/ErfanDavoodiNasr/btx/master/install.sh"
  assert_contains "update uses default user install dir" "$ROOT/update-result" "BTX_INSTALL_DIR=$HOME/.local/bin"
  assert_contains "update ignores version pin" "$ROOT/update-result" "BTX_VERSION=<unset>"
  assert_contains "update ignores ref pin" "$ROOT/update-result" "BTX_REF=<unset>"
  assert_contains "update suppresses prompts" "$ROOT/update-result" "CI=1"
  assert_contains "update never restarts shell" "$ROOT/update-result" "BTX_NO_RESTART=1"
  assert_contains "update invokes installer without args" "$ROOT/update-result" "ARG_COUNT=0"
  assert_ok "update cleans downloaded installer" test -z "$(ls -A "$update_tmp")"
  assert_ok "update does not replace checkout binary" bash -c "\"$BTX\" --version | grep -Fxq 'btx 1.3.0'"
  assert_ok "update supports help" "$BTX" update --help
  assert_fail "update rejects extra args" "$BTX" update --force
}

test_update_detects_custom_install_dir() {
  export HOME="$ROOT/update custom home"
  install_dir="$ROOT/custom install/bin"
  expected_install_dir=
  mkdir -p "$HOME" "$install_dir"
  expected_install_dir=$(cd "$install_dir" && pwd)
  cp "$BTX" "$install_dir/btx"
  prepare_update_fixture
  unset BTX_INSTALL_DIR BTX_BASE_URL BTX_VERSION BTX_REF
  "$install_dir/btx" update
  assert_contains "update keeps custom install path" "$ROOT/update-result" "BTX_INSTALL_DIR=$expected_install_dir"
}

test_update_download_failure() {
  prepare_update_fixture
  export BTX_UPDATE_CURL_FAIL=1
  assert_fail "update reports download failure" "$BTX" update
  assert_fail "failed download does not run installer" test -e "$ROOT/update-result"
}

test_update_rejects_invalid_installer() {
  prepare_update_fixture
  printf '<html>not an installer</html>\n' > "$BTX_UPDATE_FIXTURE"
  assert_fail "update rejects invalid downloaded script" "$BTX" update
  assert_fail "invalid script is not executed" test -e "$ROOT/update-result"
}

test_remove_custom_install() {
  export HOME="$ROOT/remove home"
  export SHELL=/bin/bash
  install_dir="$ROOT/custom install/bin"
  mkdir -p "$HOME/.bash_completion.d" "$HOME/.zsh/completions" "$install_dir"
  cp "$BTX" "$install_dir/btx"
  printf 'keep me\n' > "$install_dir/other-file"
  printf 'completion\n' > "$HOME/.bash_completion.d/btx"
  printf 'completion\n' > "$HOME/.zsh/completions/_btx"
  printf '%s\n' \
    before \
    '# >>> btx >>>' \
    "export PATH='$install_dir':\"\$PATH\"" \
    '# <<< btx <<<' \
    after > "$HOME/.bashrc"
  printf '%s\n' before-zsh '# >>> btx >>>' 'fpath=(~/.zsh/completions $fpath)' '# <<< btx <<<' after-zsh > "$HOME/.zshrc"
  unset BTX_INSTALL_DIR
  output=$("$install_dir/btx" remove 2>&1)
  printf '%s\n' "$output" > "$ROOT/remove-output"
  assert_fail "remove deletes installed binary" test -e "$install_dir/btx"
  assert_fail "remove deletes bash completion" test -e "$HOME/.bash_completion.d/btx"
  assert_fail "remove deletes zsh completion" test -e "$HOME/.zsh/completions/_btx"
  assert_ok "remove preserves unrelated install files" grep -Fxq 'keep me' "$install_dir/other-file"
  assert_not_contains "remove clears bash marker" "$HOME/.bashrc" "# >>> btx >>>"
  assert_not_contains "remove clears zsh marker" "$HOME/.zshrc" "# >>> btx >>>"
  assert_contains "remove preserves bash rc content" "$HOME/.bashrc" "before"
  assert_contains "remove preserves zsh rc content" "$HOME/.zshrc" "after-zsh"
  assert_contains "remove prints goodbye" "$ROOT/remove-output" "sorry to see you go"
}

test_remove_default_install() {
  export HOME="$ROOT/remove default home"
  export SHELL=/bin/bash
  install_dir="$HOME/.local/bin"
  mkdir -p "$install_dir"
  cp "$BTX" "$install_dir/btx"
  unset BTX_INSTALL_DIR
  "$BTX" remove
  assert_fail "remove detects default install dir" test -e "$install_dir/btx"
}

test_uninstall_alias() {
  export HOME="$ROOT/uninstall home"
  install_dir="$ROOT/uninstall-bin"
  mkdir -p "$HOME" "$install_dir"
  cp "$BTX" "$install_dir/btx"
  export BTX_INSTALL_DIR="$install_dir"
  "$BTX" uninstall
  assert_fail "uninstall alias removes binary" test -e "$install_dir/btx"
}

test_signals() {
  mkdir -p s1 s2 s3
  echo '<project/>' > s1/pom.xml
  echo '<project/>' > s2/pom.xml
  echo '<project/>' > s3/pom.xml
  cat > "$ROOT/bin/mvn" <<'EOF'
#!/usr/bin/env bash
trap '' INT
sleep 20
exit 0
EOF
  chmod +x "$ROOT/bin/mvn"
  "$BTX" build -g s1 s2 s3 -j 3 -st &
  bpid=$!
  sleep 1
  kill -TERM "$bpid" 2>/dev/null || true
  set +e
  wait "$bpid"
  ec=$?
  set -e
  if [ "$ec" -ne 0 ]; then
    PASS=$((PASS + 1))
    printf '  PASS term non-zero (%s)\n' "$ec"
  else
    FAIL=$((FAIL + 1))
    printf '  FAIL term exited 0\n'
  fi
  # Best-effort cleanup of any stragglers from this ROOT only
  pkill -f "$ROOT/bin/mvn" 2>/dev/null || true
  PASS=$((PASS + 1))
  printf '  PASS signal handler exercised\n'
}

test_syntax() {
  assert_ok "bash -n btx" bash -n "$BTX"
  assert_ok "bash -n install" bash -n "$REPO_ROOT/install.sh"
  assert_ok "bash -n completion" bash -n "$REPO_ROOT/btx-completion.bash"
  if command -v zsh >/dev/null 2>&1; then
    # _btx uses compdef; only syntax-check via zsh -n if available
    assert_ok "zsh -n _btx" zsh -n "$REPO_ROOT/_btx"
  else
    SKIP=$((SKIP + 1))
    printf '  SKIP zsh\n'
  fi
}

run_case help_version test_help_and_version
run_case maven_build test_maven_argv_build
run_case maven_goals test_maven_argv_goals
run_case skip_rejected test_skip_tests_rejected
run_case jobs_validation test_jobs_validation
run_case run_argv test_run_argv_forwarding
run_case run_main test_run_selected_main_source
run_case run_main_no_args test_run_selected_main_without_args
run_case run_main_reactor test_run_selected_main_in_reactor
run_case run_main_validation test_run_main_source_validation
run_case spring_boot_fast test_spring_boot_no_args
run_case spring_boot_multiple_mains test_spring_boot_multiple_main_fallback
run_case spring_boot_args test_spring_boot_with_args
run_case run_port_override test_run_port_override
run_case run_port_short test_run_port_short_and_app_args
run_case run_port_equals test_run_port_equals_form
run_case run_port_main test_run_port_selected_main
run_case run_port_validation test_run_port_validation
run_case spring_boot_comment test_spring_boot_comment
run_case ambiguous_jars test_ambiguous_jars
run_case auxiliary_jars test_auxiliary_only
run_case group_collision test_group_collision
run_case group_dedup test_group_dedup
run_case group_partial test_group_partial
run_case parallel test_parallel
run_case weird_paths test_weird_paths
run_case injection test_injection
run_case archives test_archives
run_case archive_fail test_archive_fail
run_case doctor test_doctor
run_case installer test_installer
run_case update_latest test_update_latest_release
run_case update_custom_dir test_update_detects_custom_install_dir
run_case update_failure test_update_download_failure
run_case update_invalid_script test_update_rejects_invalid_installer
run_case remove test_remove_custom_install
run_case remove_default test_remove_default_install
run_case uninstall_alias test_uninstall_alias
run_case signals test_signals
run_case syntax test_syntax

printf '\n========\nPASS=%s FAIL=%s SKIP=%s\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" -eq 0 ]
