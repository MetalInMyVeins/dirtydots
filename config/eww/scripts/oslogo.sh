#!/usr/bin/env bash
. /etc/os-release
case "$ID" in
  arch)       g=$'\uf303' ;;
  endeavouros) g=$'\uf322' ;;
  manjaro)    g=$'\uf312' ;;
  debian)     g=$'\uf306' ;;
  ubuntu)     g=$'\uf31b' ;;
  linuxmint)  g=$'\uf30e' ;;
  fedora)     g=$'\uf30a' ;;
  gentoo)     g=$'\uf30d' ;;
  nixos)      g=$'\uf313' ;;
  alpine)     g=$'\uf300' ;;
  void)       g=$'\uf32e' ;;
  opensuse*)  g=$'\uf314' ;;
  *)          g=$'\uf17c' ;;   # generic Tux
esac
printf '%s' "$g"
