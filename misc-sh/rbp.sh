#!/bin/bash

#═══════════════════════════════════════════════════════════════════════════════#
#                     5G NR SIGNAL PARAMETER SCANNER v2.1                        #
#                   Advanced Brute-Force Parameter Optimizer                      #
#═══════════════════════════════════════════════════════════════════════════════#

# Terminal colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
RESET='\033[0m'

# Configuration
CONFIG_FILE="iq_test.toml"
SNIFFER_BIN="./build/5g-sniffer/5g-sniffer"
TIMEOUT_DURATION="8"
VERBOSE=0

print_banner() {
    echo ""
    echo "    ╔═══════════════════════════════════════════════════════════════════╗"
    echo "    ║     ███████╗ ██████╗     ███████╗ ██████╗ █████╗ ███╗   ██╗     ║"
    echo "    ║     ██╔════╝██╔════╝     ██╔════╝██╔════╝██╔══██╗████╗  ██║     ║"
    echo "    ║     ███████╗██║  ███╗    ███████╗██║     ███████║██╔██╗ ██║     ║"
    echo "    ║     ╚════██║██║   ██║    ╚════██║██║     ██╔══██║██║╚██╗██║     ║"
    echo "    ║     ███████║╚██████╔╝    ███████║╚██████╗██║  ██║██║ ╚████║     ║"
    echo "    ║     ╚══════╝ ╚═════╝     ╚══════╝ ╚═════╝╚═╝  ╚═╝╚═╝  ╚═══╝     ║"
    echo "    ║                   PARAMETER OPTIMIZATION ENGINE                   ║"
    echo "    ╚═══════════════════════════════════════════════════════════════════╝"
    echo "                         Version 2.1.0"
    echo ""
}

print_section() {
    local title="$1"
    echo ""
    echo "┌────────────────────────────────────────────────────────────────────────┐"
    echo "│                          $title                           │"
    echo "└────────────────────────────────────────────────────────────────────────┘"
}

log_message() {
    local level="$1"
    local message="$2"
    
    case "$level" in
        "SUCCESS") echo -e "${GREEN}[✓]${RESET} $message" ;;
        "ERROR")   echo -e "${RED}[✗]${RESET} $message" ;;
        "INFO")    echo -e "${BLUE}[i]${RESET} $message" ;;
        "WARN")    echo -e "${YELLOW}[!]${RESET} $message" ;;
        "DEBUG")   [[ $VERBOSE -eq 1 ]] && echo -e "${CYAN}[D]${RESET} $message" ;;
    esac
}

# Function to update a value in the TOML file
update_toml_value() {
    local key="$1"
    local new_value="$2"
    sed -i "s/^\($key *= *\).*/\1$new_value/" "$CONFIG_FILE"
}

# Ensure previous processes are terminated before starting
cleanup_processes() {
    pkill -f "5g-sniffer" 2>/dev/null || true
    ps aux | grep 5g-sniffer | grep -v grep | awk '{print $2}' | xargs kill -9 2>/dev/null || true
}

# Progress bar
progress_bar() {
    local current=$1
    local total=$2
    local width=50
    
    if [[ $total -eq 0 ]]; then
        return
    fi
    
    local percent=$((current * 100 / total))
    local filled=$((current * width / total))
    local empty=$((width - filled))
    
    printf "\r${CYAN}Progress: [${GREEN}"
    printf "%*s" $filled | tr ' ' '='
    printf "${RESET}"
    printf "%*s" $empty
    printf "${CYAN}] %d%% (%d/%d)${RESET}" $percent $current $total
}

validate_setup() {
    print_section "VALIDATING SETUP"
    
    if [[ ! -f "$CONFIG_FILE" ]]; then
        log_message "ERROR" "Config file not found: $CONFIG_FILE"
        exit 1
    fi
    log_message "SUCCESS" "Config file found: $CONFIG_FILE"
    
    if [[ ! -x "$SNIFFER_BIN" ]]; then
        log_message "ERROR" "Sniffer binary not found or not executable: $SNIFFER_BIN"
        exit 1
    fi
    log_message "SUCCESS" "Sniffer binary found: $SNIFFER_BIN"
    
    if ! command -v timeout >/dev/null 2>&1; then
        log_message "ERROR" "timeout command not found"
        exit 1
    fi
    log_message "SUCCESS" "All prerequisites validated"
}

main() {
    print_banner
    validate_setup
    
    print_section "SCANNING PARAMETERS"
    log_message "INFO" "Starting parameter sweep..."
    log_message "INFO" "PRB range: 25-35, Offset range: 420-430 (focused test)"
    log_message "INFO" "Timeout per test: ${TIMEOUT_DURATION}s"
    echo ""
    
    local test_count=0
    local total_tests=$((11 * 11))  # 11 PRBs * 11 offsets
    local successes=0
    
    # Loop through num_prbs from 25 to 35 (focused around known working value of 30)
    for num_prbs in {25..35}; do
        update_toml_value "num_prbs" "$num_prbs"
        
        # Focus around known working offset of 426
        for subcarrier_offset in $(seq 420 430); do
            ((test_count++))
            update_toml_value "subcarrier_offset" "$subcarrier_offset"
            
            # Show progress every 100 tests
            if (( test_count % 100 == 0 )); then
                progress_bar $test_count $total_tests
            fi
            
            # Ensure previous processes are killed
            cleanup_processes
            
            # Run the sniffer and capture output
            local output=$(timeout "$TIMEOUT_DURATION" "$SNIFFER_BIN" "$CONFIG_FILE" 2>&1 || true)
            
            # Count detections - only DCI counts as real success
            local dci_count=$(echo "$output" | grep -c "Found DCI" 2>/dev/null || echo "0")
            local mib_count=$(echo "$output" | grep -c "Got MIB" 2>/dev/null || echo "0")
            
            # Ensure variables are numbers
            [[ ! "$dci_count" =~ ^[0-9]+$ ]] && dci_count=0
            [[ ! "$mib_count" =~ ^[0-9]+$ ]] && mib_count=0
            
            # Only consider DCI detections as successful
            local success_threshold=50  # Need at least 50 DCI detections
            
            # Check if we found something good - focus on DCI detections
            if [[ $dci_count -ge $success_threshold ]]; then
                ((successes++))
                echo ""
                echo ""
                log_message "SUCCESS" "FOUND DCI SIGNALS! 🎯"
                echo "    Parameters: PRBs=$num_prbs, Offset=$subcarrier_offset"
                echo "    Detections: DCI=$dci_count, MIB=$mib_count"
                echo ""
                
                # Extract max correlation if available
                local max_corr=$(echo "$output" | grep -oP "correlation is \K[0-9.]+" | sort -rn | head -1 || echo "N/A")
                if [[ "$max_corr" != "N/A" ]]; then
                    echo "    Max Correlation: $max_corr"
                fi
                
                # Show first few DCI detections as examples
                echo "    Sample DCI detections:"
                echo "$output" | grep "Found DCI" | head -5 | sed 's/^/        /'
                echo "        ... (and $((dci_count - 5)) more DCI detections)"
                echo ""
                echo "════════════════════════════════════════════════════════════════════"
                
                # Ask user if they want to continue
                echo ""
                read -p "Continue searching? (y/N): " -n 1 -r
                echo ""
                if [[ ! $REPLY =~ ^[Yy]$ ]]; then
                    break 2
                fi
                echo ""
            elif [[ $mib_count -gt 0 ]]; then
                # Found MIB but no DCI - not our target but show progress occasionally
                if (( test_count % 100 == 0 )); then
                    log_message "INFO" "Found $mib_count MIB signals at PRBs=$num_prbs, Offset=$subcarrier_offset (looking for DCI...)"
                fi
            fi
            
            cleanup_processes
        done
    done
    
    # Final progress
    progress_bar $test_count $total_tests
    echo ""
    echo ""
    
    print_section "SCAN COMPLETE"
    echo ""
    echo "╔════════════════════════════════════════════════════════════════╗"
    echo "║                      FINAL RESULTS                             ║"
    echo "╚════════════════════════════════════════════════════════════════╝"
    echo ""
    echo "Tests performed: $test_count"
    echo "Successful configurations: $successes"
    if [[ $test_count -gt 0 ]]; then
        local success_rate=$((successes * 100 / test_count))
        echo "Success rate: ${success_rate}%"
    fi
    echo ""
    echo "═══════════════════════════════════════════════════════════════"
    echo "Scan completed: $(date)"
    echo "═══════════════════════════════════════════════════════════════"
    
    cleanup_processes
}

# Handle Ctrl+C gracefully
trap 'echo -e "\n${YELLOW}[!]${RESET} Scan interrupted by user"; cleanup_processes; exit 130' INT

# Set verbose mode if requested
if [[ "$1" == "-v" ]] || [[ "$1" == "--verbose" ]]; then
    VERBOSE=1
    shift
fi

# Run main function
main "$@"
