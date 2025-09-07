#!/bin/bash

# Live DCI counter
DCI_COUNT=0
declare -A RNTI_COUNT
declare -A SIZE_COUNT
declare -A AL_COUNT
CORRELATIONS=""

while IFS= read -r line; do
    if [[ "$line" == *"Found DCI PDCCH DCI:"* ]]; then
        ((DCI_COUNT++))
        
        if [[ "$line" =~ RNTI\ =\ ([0-9]+) ]]; then
            ((RNTI_COUNT[${BASH_REMATCH[1]}]++))
        fi
        
        if [[ "$line" =~ DCI\ size\ ([0-9]+) ]]; then
            ((SIZE_COUNT[${BASH_REMATCH[1]}]++))
        fi
        
        if [[ "$line" =~ AL\ =\ ([0-9]+) ]]; then
            ((AL_COUNT[${BASH_REMATCH[1]}]++))
        fi
        
        if [[ "$line" =~ correlation\ is\ ([0-9.]+) ]]; then
            CORRELATIONS="$CORRELATIONS ${BASH_REMATCH[1]}"
        fi
        
        if (( DCI_COUNT % 10 == 0 )); then
            echo -ne "\rDCIs: $DCI_COUNT"
        fi
    fi
done

echo -e "\n========== DCI ANALYSIS SUMMARY =========="
printf "Total DCIs: %d\n" $DCI_COUNT

echo -n "RNTIs: "
for rnti in $(printf '%s\n' "${!RNTI_COUNT[@]}" | sort -n); do
    printf "%d:%d " $rnti "${RNTI_COUNT[$rnti]}"
done
echo

if [ -n "$CORRELATIONS" ]; then
    MIN=$(echo $CORRELATIONS | tr ' ' '\n' | sort -n | head -1)
    MAX=$(echo $CORRELATIONS | tr ' ' '\n' | sort -n | tail -1)
    AVG=$(echo $CORRELATIONS | tr ' ' '\n' | awk '{sum+=$1} END {print sum/NR}')
    printf "Correlation: %.3f-%.3f (avg %.3f)\n" $MIN $MAX $AVG
fi

echo -n "DCI sizes: "
for size in $(printf '%s\n' "${!SIZE_COUNT[@]}" | sort -n); do
    printf "%d:%d " $size "${SIZE_COUNT[$size]}"
done
echo

echo -n "Aggregation levels: "
for al in $(printf '%s\n' "${!AL_COUNT[@]}" | sort -n); do
    printf "%d:%d " $al "${AL_COUNT[$al]}"
done
echo
echo "=========================================="
