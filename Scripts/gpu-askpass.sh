#!/bin/sh

case "${1-}" in
    *"'s password:"*|[Pp]assword:*)
        [ -p "${MINORI_GPU_ASKPASS_FIFO-}" ] || exit 1
        exec /bin/cat "$MINORI_GPU_ASKPASS_FIFO"
        ;;
esac
exit 1
