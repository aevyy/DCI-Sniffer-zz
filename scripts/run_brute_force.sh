#!/bin/bash
num_of = -500
if [ $EUID -ne 0 ]; then
    echo "Script must be run as root"
    exit 1
fi

# Configuration file
CONFIG_FILE="iq_test.toml"

# Function to update a value in the TOML file
update_toml_value() {
    local key="$1"
    local new_value="$2"
    sed -i "s/^\($key *= *\).*/\1$new_value/" "$CONFIG_FILE"
}

# Ensure previous processes are terminated before starting
cleanup_processes() {
    echo "Cleaning up previous processes..."
    pkill -f "5g_sniffer"
    #sleep 2  # Give time for processes to exit
    ps aux | grep 5g_sniffer | grep -v grep | awk '{print $2}' | xargs kill -9 2>/dev/null
    #sleep 1
}

# Loop through num_prbs from 30 to 106
#for num_prbs in {30..106}; do
for num_prbs in {30..270}; do
    update_toml_value "num_prbs" "$num_prbs"
    echo "Set num_prbs = $num_prbs"
	
    for subcarrier_offset in $(seq -500 500); do
        update_toml_value "subcarrier_offset" "$subcarrier_offset"
        echo "Running with num_prbs=$num_prbs, subcarrier_offset=$subcarrier_offset"

        # Ensure previous processes are killed
        cleanup_processes

        # Run the sniffer script and capture its output
        output=$(timeout 0.4 ./build/5g-sniffer/5g-sniffer "$CONFIG_FILE" 2>&1)

        # Print the current parameters and sniffer output
        echo "Current parameters: num_prbs=$num_prbs, subcarrier_offset=$subcarrier_offset"
        echo "Sniffer output:"
        echo "$output"

        # Check if "PDCCH" is in the output
        if echo "$output" | grep -q "Found DCI PDCCH DCI"; then
            echo "PDCCH found, stopping the script."
            cleanup_processes
            exit 0  # Exit the script if "PDCCH" is found
        fi

        # Extra cleanup to ensure process is completely gone
        cleanup_processes
    done
done

