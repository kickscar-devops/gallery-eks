#!/usr/bin/env bash
#
# tools/fmt.sh — 예제 디렉터리의 .tf 파일을 terraform fmt로 정렬한다
#
# 사용법:
#   tools/fmt.sh [-c] [-d] [대상 경로...]
#
#   (옵션 없음)  정렬하고, 변경된 파일을 출력한다
#   -c          검사만 한다. 정렬이 필요한 파일을 출력하고 종료 코드 3을 반환한다 (파일은 변경하지 않는다)
#   -d          변경 내용을 diff로 함께 출력한다 (-c 없이 사용하면 정렬도 수행한다)
#   대상 경로    생략하면 infra 디렉터리
#
# 예:
#   tools/fmt.sh                       # 전체 정렬
#   tools/fmt.sh -c                    # 커밋 전 검사
#   tools/fmt.sh -d infra/gallery

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

TF="$(command -v terraform || true)"
[[ -z "$TF" && -x "$HOME/.tfenv/bin/terraform" ]] && TF="$HOME/.tfenv/bin/terraform"
[[ -z "$TF" ]] && { echo "terraform을 찾을 수 없다" >&2; exit 1; }

CHECK=0
DIFF=0
while getopts "cdh" opt; do
  case "$opt" in
    c) CHECK=1 ;;
    d) DIFF=1 ;;
    h) sed -n "3,17p" "$0"; exit 0 ;;
    *) exit 1 ;;
  esac
done
shift $((OPTIND - 1))

TARGETS=()
if [[ $# -gt 0 ]]; then
  for t in "$@"; do TARGETS+=("$(cd "$t" && pwd)"); done
else
  for t in "$ROOT"/infra; do [[ -d "$t" ]] && TARGETS+=("$t"); done
fi

ARGS=(-list=true)
[[ $CHECK -eq 1 ]] && ARGS+=(-check)
[[ $DIFF -eq 1 ]] && ARGS+=(-diff)

count=0
status=0

# .tf 파일이 있는 디렉터리마다 실행한다 (.terraform 아래 provider · module 사본은 제외)
while IFS= read -r -d "" dir; do
  out="$("$TF" fmt "${ARGS[@]}" "$dir" 2>&1)"
  rc=$?
  if [[ -n "$out" ]]; then
    while IFS= read -r line; do
      if [[ "$line" == *.tf && "$line" != "--- "* && "$line" != "+++ "* ]]; then
        echo "${dir#"$ROOT"/}/${line##*/}"
        count=$((count + 1))
      else
        echo "$line"
      fi
    done <<< "$out"
  fi
  [[ $rc -ne 0 ]] && status=$rc
done < <(find "${TARGETS[@]}" -type d -name .terraform -prune -o -type f -name "*.tf" -printf "%h\0" | sort -zu)

if [[ $CHECK -eq 1 ]]; then
  [[ $count -eq 0 ]] && echo "fmt: 정렬이 필요한 파일 없음" || echo "fmt: 정렬이 필요한 파일 ${count}개"
else
  echo "fmt: ${count}개 파일 정렬"
fi

exit $status
