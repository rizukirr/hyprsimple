#!/bin/bash

# Exit 0 if this machine has an NVIDIA GPU. Used as a condition, not run for
# output:
#
#   if hw-nvidia.sh; then ...
#
# Answers only the yes or no. install.sh makes its own lspci call, because the
# device ID decides which driver a card needs, and a boolean cannot carry it.

lspci 2>/dev/null | grep -qi 'nvidia'
