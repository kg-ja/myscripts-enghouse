#!/usr/bin/env bash
set -euo pipefail

sipp_dirs=(/root/sipp-3.7.3 /root/sipp-3.7.7 /src/sipp-3.8.0 /root/src/sipp-3.8.0)
pcap_destination=/home/pcap

if (( EUID != 0 )); then
    printf 'Run this script as root to access /root and write to /home.\n' >&2
    exit 1
fi

for sipp_dir in "${sipp_dirs[@]}"; do
    if [[ ! -d "$sipp_dir" ]]; then
        printf 'Skipping missing directory: %s\n' "$sipp_dir"
        continue
    fi

    printf 'Checking XML files in %s\n' "$sipp_dir"
    find -H "$sipp_dir" -type f -name '*.xml' -exec bash -c '
        set -e
        for xml_file do
            if grep -Eq "/root/sipp-3\.7\.(3|7)/" -- "$xml_file"; then
                cp -pn -- "$xml_file" "$xml_file.bak"
                sed -Ei "s#/root/sipp-3\.7\.(3|7)/#/home/#g" -- "$xml_file"
                printf "Updated: %s\n" "$xml_file"
            else
                status=$?
                if (( status != 1 )); then
                    exit "$status"
                fi
            fi
        done
    ' bash {} +

    if [[ -d "$sipp_dir/pcap" ]]; then
        mkdir -p -- "$pcap_destination"
        cp -an -- "$sipp_dir/pcap/." "$pcap_destination/"
        printf 'Processed PCAP folder: %s/pcap\n' "$sipp_dir"
    fi
done
