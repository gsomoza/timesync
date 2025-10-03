#!/usr/bin/env bash

# Bash script to recursively copy contents of a directory to a MinIO/S3 bucket
# Requires: mc (MinIO client)
# Supports clearing existing contents with -c flag and cleans up temporary alias

set -e

# Usage function
usage() {
    echo "Usage: $0 [-a access_key] [-s secret_key] [-e endpoint] [-b bucket] [-d local_dir] [-m mc_alias] [-c]"
    echo
    echo "Options:"
    echo "  -a ACCESS_KEY   S3 Access Key (fallback to S3_ACCESS_KEY env var)"
    echo "  -s SECRET_KEY   S3 Secret Key (fallback to S3_SECRET_KEY env var)"
    echo "  -e ENDPOINT     S3 Endpoint URL (fallback to S3_ENDPOINT env var)"
    echo "  -b BUCKET       Bucket name (fallback to BUCKET_NAME env var)"
    echo "  -d LOCAL_DIR    Local directory to upload (default: dist, fallback to LOCAL_DIR env var)"
    echo "  -m MC_ALIAS     Use existing mc alias (skips credential setup and cleanup)"
    echo "  -c              Clear existing contents of the bucket before uploading"
    echo "  -h              Show this help message"
    echo
    echo "Examples:"
    echo "  # Uses 'dist' directory by default"
    echo "  $0 -m myalias -b mybucket"
    echo
    echo "  # Override with command line argument"
    echo "  $0 -m myalias -b mybucket -d build"
    echo
    echo "  # Override with environment variable"
    echo "  LOCAL_DIR=build $0 -m myalias -b mybucket"
    echo
    echo "  # Command line takes precedence over environment"
    echo "  LOCAL_DIR=build $0 -m myalias -b mybucket -d dist"
    echo
    echo "  # Using temporary credentials (original behavior)"
    echo "  $0 -a ACCESS_KEY -s SECRET_KEY -e http://localhost:9000 -b mybucket -d ./dist"
    echo
    echo "  # Using environment variables with existing alias"
    echo "  BUCKET_NAME=mybucket LOCAL_DIR=./dist $0 -m myalias"
    exit 1
}

# Parse command-line arguments
CLEAR_BUCKET=false
MC_ALIAS_PROVIDED=""
while getopts "a:s:e:b:d:m:ch" opt; do
    case $opt in
        a) S3_ACCESS_KEY="$OPTARG" ;;
        s) S3_SECRET_KEY="$OPTARG" ;;
        e) S3_ENDPOINT="$OPTARG" ;;
        b) BUCKET_NAME="$OPTARG" ;;
        d) LOCAL_DIR="$OPTARG" ;;
        m) MC_ALIAS_PROVIDED="$OPTARG" ;;
        c) CLEAR_BUCKET=true ;;
        h) usage ;;
        *) usage ;;
    esac
done

# Function to prompt or use env fallback
prompt_or_env() {
    local var_name="$1"
    local prompt_msg="$2"
    local value="${!var_name}"

    if [ -z "$value" ]; then
        read -rp "$prompt_msg: " value
    fi

    if [ -z "$value" ]; then
        echo "Error: $var_name not set."
        exit 1
    fi

    echo "$value"
}

# Function to get value with default (no prompting)
get_with_default() {
    local var_name="$1"
    local default_value="$2"
    local value="${!var_name}"

    if [ -z "$value" ]; then
        value="$default_value"
    fi

    echo "$value"
}

# Set up MC alias - either use provided one or create temporary
if [ -n "$MC_ALIAS_PROVIDED" ]; then
    # Use existing alias
    MC_ALIAS="$MC_ALIAS_PROVIDED"
    USE_EXISTING_ALIAS=true
    echo "Using existing mc alias: $MC_ALIAS"
    
    # Verify the alias exists
    if ! mc alias ls | grep -q "^$MC_ALIAS"; then
        echo "Error: MC alias '$MC_ALIAS' not found. Available aliases:"
        mc alias ls
        exit 1
    fi
else
    # Create temporary alias with credentials
    USE_EXISTING_ALIAS=false
    
    # Prompt or fallback for credentials
    S3_ACCESS_KEY=$(prompt_or_env "S3_ACCESS_KEY" "Enter S3 Access Key")
    S3_SECRET_KEY=$(prompt_or_env "S3_SECRET_KEY" "Enter S3 Secret Key")
    S3_ENDPOINT=$(prompt_or_env "S3_ENDPOINT" "Enter S3 Endpoint (e.g., http://127.0.0.1:9000)")
    
    # Configure temporary mc alias
    MC_ALIAS="mys3temp"
    mc alias set "$MC_ALIAS" "$S3_ENDPOINT" "$S3_ACCESS_KEY" "$S3_SECRET_KEY" --api S3v4
fi

# Common prompts regardless of alias type
BUCKET_NAME=$(prompt_or_env "BUCKET_NAME" "Enter S3 Bucket Name")
LOCAL_DIR=$(get_with_default "LOCAL_DIR" "dist")

echo "Using local directory: $LOCAL_DIR"

# Validate LOCAL_DIR exists
if [ ! -d "$LOCAL_DIR" ]; then
    echo "Error: Local directory '$LOCAL_DIR' does not exist."
    exit 1
fi

# Ensure alias is removed on exit or error (only for temporary aliases)
cleanup() {
    if [ "$USE_EXISTING_ALIAS" = false ]; then
        echo "Removing temporary mc alias '$MC_ALIAS'..."
        mc alias rm "$MC_ALIAS" || true
    fi
}
trap cleanup EXIT

# Optionally clear existing bucket contents
if [ "$CLEAR_BUCKET" = true ]; then
    echo "Clearing existing contents of bucket '$BUCKET_NAME'..."
    mc rm -r --force "$MC_ALIAS/$BUCKET_NAME/"
    echo "Bucket cleared."
fi

# Copy contents recursively (not the directory itself)
echo "Uploading contents of '$LOCAL_DIR' to bucket '$BUCKET_NAME'..."
mc cp -r "$LOCAL_DIR/" "$MC_ALIAS/$BUCKET_NAME/"

echo "Upload completed successfully."