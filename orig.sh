#!/bin/bash

# Usage: ./orig.sh [config_file] [iq_file]
CONFIG_FILE="${1:-iq_test.toml}"
IQ_FILE="${2}"

echo "Using config file: $CONFIG_FILE"
if [ -n "$IQ_FILE" ]; then
    echo "Will update IQ file to: $IQ_FILE"
fi

# Function to update a value in the TOML file
update_toml_value() {
    local key="$1"
    local new_value="$2"
    sed -i "s|^$key *= *.*|$key = $new_value|" "$CONFIG_FILE"
}

# Get current offset from config file
get_current_offset() {
    grep "subcarrier_offset" "$CONFIG_FILE" | head -1 | sed 's/.*= *//'
}

# Get current PRBs from config file
get_current_prbs() {
    grep "num_prbs" "$CONFIG_FILE" | head -1 | sed 's/.*= *//'
}

# Update IQ file path if provided
if [ -n "$IQ_FILE" ]; then
    update_toml_value "file_path" "\"$IQ_FILE\""
fi

# Get starting offset from current config
CURRENT_OFFSET=$(get_current_offset)
# Get starting PRBs from current config
CURRENT_PRBS=$(get_current_prbs)
TOTAL_TESTS=0

# Ensure previous processes are terminated before starting
cleanup_processes() {
    pkill -f "5g-sniffer"
    ps aux | grep 5g-sniffer | grep -v grep | awk '{print $2}' | xargs kill -9 2>/dev/null
}

# Start from current config values and increment/decrement systematically
echo "Starting from PRBs: $CURRENT_PRBS, offset: $CURRENT_OFFSET"
for prb_delta in 0 1 -1 2 -2 3 -3 4 -4 5 -5 10 -10 15 -15 20 -20 25 -25 30 -30; do
    num_prbs=$((CURRENT_PRBS + prb_delta))
    if [ $num_prbs -lt 1 ]; then continue; fi  # Skip negative PRBs
    
    update_toml_value "num_prbs" "$num_prbs"
    echo "Testing PRBs = $num_prbs (delta: $prb_delta)"
	
    # Start from current offset and increment up to +100
    for offset in $(seq $CURRENT_OFFSET $((CURRENT_OFFSET + 100))); do
        ((TOTAL_TESTS++))
        update_toml_value "subcarrier_offset" "$offset"
        
        if (( TOTAL_TESTS % 10 == 0 )); then
            echo "Progress: Test #$TOTAL_TESTS - PRBs=$num_prbs, offset=$offset"
        fi

        cleanup_processes

        # Run the sniffer and capture output
        output=$(timeout 8 ./build/5g-sniffer/5g-sniffer "$CONFIG_FILE" 2>&1)

        # Check if "Found DCI" is in the output
        if echo "$output" | grep -q "Found DCI PDCCH DCI:"; then
            echo ""
            echo "SUCCESS: Found DCI at PRBs=$num_prbs, offset=$offset (Test #$TOTAL_TESTS)"
            echo "$output"
            cleanup_processes
            exit 0
        fi

        cleanup_processes
    done
    
    # Then go negative from current-1 down to current-100
    for offset in $(seq $((CURRENT_OFFSET - 1)) -1 $((CURRENT_OFFSET - 100))); do
        ((TOTAL_TESTS++))
        update_toml_value "subcarrier_offset" "$offset"
        
        if (( TOTAL_TESTS % 10 == 0 )); then
            echo "Progress: Test #$TOTAL_TESTS - PRBs=$num_prbs, offset=$offset"
        fi

        cleanup_processes

        # Run the sniffer and capture output
        output=$(timeout 8 ./build/5g-sniffer/5g-sniffer "$CONFIG_FILE" 2>&1)

        # Check if "Found DCI" is in the output
        if echo "$output" | grep -q "Found DCI"; then
            echo ""
            echo "SUCCESS: Found DCI at PRBs=$num_prbs, offset=$offset (Test #$TOTAL_TESTS)"
            echo "$output"
            cleanup_processes
            exit 0
        fi

        cleanup_processes
    done
done
