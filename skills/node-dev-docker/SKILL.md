---
name: node-dev-docker
description: Use this skill whenever you need to run Node/npm/Angular tooling (npm ci, npm install, npm run build, npm test, npm run lint, ng, tsc, eslint) in a repository and node_modules or the right Node version is not available on the host. Runs commands in the user's local `nodejs-dev:latest` Docker image (Node 20.20.2, npm 11.7.0, yarn 1.22.22, git) with the repo mounted. Triggers on: build the project, run the tests, npm ci, lint, type-check, "can you build this", missing node_modules.
---

# Node dev work in `nodejs-dev:latest`

The host has no `node_modules` for most repos. Run Node tooling in the user's local image instead of installing on the host.

## Image facts (verified)

- Tag: `nodejs-dev:latest` (Alpine, Node 20.20.2, npm 11.7.0, yarn 1.22.22, git). No pnpm.
- Runs as root by default. Its default entrypoint/cmd (`docker-entrypoint.sh`, `/alpine-docker-init.sh`) creates an interactive user from env vars and ends in `su`. **Do not use the default entrypoint**; always override with `--entrypoint sh`.
- Always pass `--user "$(id -u):$(id -g)"` so files written into the repo (`node_modules/`, `dist/`) stay owned by the user, not root.

## Standard invocation

Run from the repo root. Replace the command after `-c`.

```sh
docker run --rm \
  --user "$(id -u):$(id -g)" \
  --entrypoint sh \
  -e HOME=/tmp/home \
  -v "$PWD":/work -w /work \
  nodejs-dev:latest \
  -c 'mkdir -p "$HOME" && npm ci --legacy-peer-deps'
```

Common commands to put after `-c`: `npm ci --legacy-peer-deps`, `npm run build`, `npm test`, `npx eslint <files>`, `npx tsc --noEmit -p tsconfig.json`.

Notes:
- `HOME=/tmp/home` avoids npm failing to write its cache as a uid with no home dir. The cache is discarded with the container (`--rm`). To keep it between runs add `-v "$HOME/.cache/npm-docker":/tmp/home/.npm`.
- **Angular UAM projects (e.g. IDM) need `--legacy-peer-deps`** (README and Dockerfile use it); plain `npm ci` fails with an ERESOLVE jest peer conflict. Check the repo's README/Dockerfile for the install flags.
- `npm run lint` in IDM runs `eslint --fix` and rewrites files; run `npx eslint <files>` without `--fix` for a read-only check.
- Prefer `npm ci` over `npm install` so `package-lock.json` is not modified. If a command unexpectedly changes the lockfile, tell the user and do not keep the change.
- Long builds: run with `run_in_background` and use a generous timeout.
- Mount only the repo. Do not mount `~/.ssh`, `~/.aws` or `~/.gitconfig` unless the task needs them.

## Private registry (`@vz/*`)

Repos here use `.npmrc` with `@vz:registry=https://nex.services.securitysvcs.verizon.com/repository/npm-private/`. The repo `.npmrc` carries no auth token and `~/.npmrc` does not exist, but in practice the registry was reachable from the container without extra auth (verified on IDM, 2026-10-09). If an install does fail with 401/403 or a network error:

- Report the exact error to the user. Do not invent credentials and do not paste tokens into commands.
- If the user supplies a token, pass it via an env var and a temporary userconfig kept outside the repo, e.g. `-e NPM_TOKEN` with `--userconfig`, never by editing the repo's `.npmrc` or committing it.
- If the container cannot resolve the registry host, try `--network host`.

## After running

- Check `git status` and make sure nothing unintended is modified (lockfile, generated files). `node_modules/` and `dist/` are normally gitignored.
- Report pass/fail with the key error lines, not the whole log.
