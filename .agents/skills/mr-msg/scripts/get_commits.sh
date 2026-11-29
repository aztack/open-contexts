#!/bin/bash

# Default values
TO=${1:-$(git rev-list HEAD --merges -1)}
FROM=${2:-HEAD}

# If TO is empty (no merges found), we might want to fallback or exit
if [ -z "$TO" ]; then
  # Fallback: get the 10 most recent commits if no merge base is found
  git log -n 10 --pretty=format:"%h - %s (%an)" "$FROM"
else
  git log "$TO..$FROM" --pretty=format:"%h - %s (%an)"
fi
