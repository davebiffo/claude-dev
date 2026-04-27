#!/bin/bash

IMAGE_NAME=claude-dev-docker

# Build the image
echo "Building Docker image..."
docker build -t ${IMAGE_NAME} -f Dockerfile .
BUILD_RESULT=$?

# Clean up
rm -f ./claude

if [ $BUILD_RESULT -eq 0 ]; then
    echo ""
    echo "  Successfully built ${IMAGE_NAME}"
    echo "  Claude Code CLI is installed in the image"
    echo "  Run with: ../../claude-dev.sh"
else
    echo ""
    echo "  Build failed"
    exit 1
fi
