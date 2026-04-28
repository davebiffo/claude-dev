#!/bin/bash

printf "\n\n"

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

docker_image=claude-dev-docker
workdir=$(pwd)
docker_user=${USER}
docker_user_uid=${UID}
location=${workdir##*/}
container_workspace=/workspace
container_name=${location}-${docker_image}

# Check if container is already running
running_container=$(docker container ls | grep ${container_name})

if [ "" != "${running_container}" ]; then
  echo "${container_name} container already running .. attaching to it"
  docker attach ${container_name}
else
  echo "Starting ${container_name} container..."

  # Check for environment file
  ENV_FILE="$HOME/.claude-dev-docker.env"
  if [ ! -f "$ENV_FILE" ]; then
    echo ""
    echo "  WARNING: Environment file not found at $ENV_FILE"
    echo "    Create it with: ANTHROPIC_AUTH_TOKEN, GitLab tokens, and GIT_REDIRECT_* settings"
    echo "    See: dockers/claude-dev-docker/.claude-dev-docker.env.example"
    echo ""
    read -p "Continue without env file? (y/n): " CONTINUE
    if [ "$CONTINUE" != "y" ] && [ "$CONTINUE" != "Y" ]; then
      echo "Exiting."
      exit 1
    fi
    ENV_FILE_ARG=""
    EKS_DETECT="SKIP"
  else
    ENV_FILE_ARG="--env-file $ENV_FILE"
    EKS_DETECT=$(grep "^EKS_DETECT=" "$ENV_FILE" 2>/dev/null | head -1 | cut -d= -f2 | tr -d '"' | tr -d "'")
    EKS_DETECT="${EKS_DETECT:-PROMPT}"
  fi

  docker run -it --rm \
      --network="host" \
      --hostname "claude-dev" \
      --name ${container_name} \
      --env docker_user=$docker_user \
      --env docker_user_uid=$docker_user_uid \
      --env WORKSPACE=$container_workspace \
      --env EKS_DETECT=$EKS_DETECT \
      $ENV_FILE_ARG \
      --mount type=bind,source=$HOME/.gitconfig,target=/root/.gitconfig \
      --mount type=bind,source=$HOME/.ssh,target=/root/.ssh,readonly \
      --mount type=bind,source=$HOME/.aws,target=/root/.aws \
      --mount type=bind,source=${workdir},target=${container_workspace} \
      --mount type=bind,source=$HOME/.claude.json,target=/root/.claude.json \
      --mount type=bind,source=$HOME/.claude,target=/root/.claude \
      --mount type=bind,source=$HOME/.local/share/claude,target=/root/.local/share/claude,readonly \
      --mount type=bind,source=${SCRIPT_DIR}/../skills,target=/root/.claude/skills \
      --mount type=bind,source=${SCRIPT_DIR}/setup-eks-access.sh,target=/usr/local/bin/setup-eks-access.sh,readonly \
      --mount type=bind,source=${SCRIPT_DIR}/../container_scripts,target=${container_workspace}/container_scripts \
      $docker_image
fi
