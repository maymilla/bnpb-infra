#!/bin/sh
set -eu

: "${PROMOTE_SSH_KEY:?isi CI variable PROMOTE_SSH_KEY (type File, environment prod)}"
: "${CI_PROJECT_PATH:?jalankan dari pipeline GitLab}"

GIT_HOST="${GIT_HOST:-gitlab-edu.itb.ac.id}"
SERVICES="${SERVICES:-}"
SRC=deploy/apps/dev/image-tags.yaml
DST=deploy/apps/prod/image-tags.yaml
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cp "$PROMOTE_SSH_KEY" "$WORK/key"
chmod 600 "$WORK/key"
export GIT_SSH_COMMAND="ssh -i $WORK/key -o IdentitiesOnly=yes -o UserKnownHostsFile=$CI_PROJECT_DIR/ci/known_hosts -o StrictHostKeyChecking=yes"

git clone --quiet --depth 1 --branch main "git@${GIT_HOST}:${CI_PROJECT_PATH}.git" "$WORK/repo"
cd "$WORK/repo"

tags() {
  awk '/^  name: /{name=$2} /imageTag:/{gsub(/"/, "", $2); print name "=" $2}' "$1"
}

tags "$SRC" > "$WORK/dev.txt"
tags "$DST" > "$WORK/prod.txt"

if [ -n "$SERVICES" ]; then
  for svc in $(echo "$SERVICES" | tr ',' ' '); do
    grep -q "^${svc}=" "$WORK/dev.txt" || { echo "Service $svc tidak ada di $SRC"; exit 1; }
  done
  selected="$(echo "$SERVICES" | tr ',' ' ')"
else
  selected="$(cut -d= -f1 "$WORK/dev.txt")"
fi

changes=""
for svc in $selected; do
  dev_tag="$(grep "^${svc}=" "$WORK/dev.txt" | cut -d= -f2)"
  prod_tag="$(grep "^${svc}=" "$WORK/prod.txt" | cut -d= -f2)"
  case "$dev_tag" in
    00000000-*) echo "Tag dev $svc masih placeholder, image belum pernah di-build"; exit 1 ;;
  esac
  if [ "$dev_tag" != "$prod_tag" ]; then
    changes="$changes $svc=$dev_tag"
  fi
done

if [ -z "$changes" ]; then
  echo "Prod sudah sama dengan dev untuk service yang dipilih, tidak ada yang dipromosikan"
  exit 1
fi

awk -v changes="$changes" '
  BEGIN { n = split(changes, items, " "); for (i = 1; i <= n; i++) { split(items[i], kv, "="); tag[kv[1]] = kv[2] } }
  /^  name: / { name = $2 }
  /imageTag:/ && (name in tag) { sub(/"[^"]*"/, "\"" tag[name] "\"") }
  { print }
' "$DST" > "$WORK/prod.yaml"
mv "$WORK/prod.yaml" "$DST"

echo "Promosi ke prod:"
for c in $changes; do echo "  $c"; done

git config user.name promote-prod
git config user.email promote-prod@bnpb.invalid
git add "$DST"
git commit --quiet -m "chore: promote$(echo "$changes" | sed 's/ /, /g; s/^,//') ke prod oleh ${GITLAB_USER_LOGIN:-unknown} [skip ci]"
git push --quiet origin HEAD:main
git log --oneline -1
