#!/bin/bash

#═══════════════════════════════════════════════════════════════════════════════#
#                     5G NR SIGNAL PARAMETER SCANNER v3.0                        #
#                Continuous Focused Parameter Search with Timing                  #
#═══════════════════════════════════════════════════════════════════════════════#
# This version starts with known good ranges and expands outward continuously
#═══════════════════════════════════════════════════════════════════════════════#

# Terminal colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
RESET='\033[0m'

# Configuration
CONFIG_FILE="iq_test.toml"
SNIFFER_BIN="./build/5g-sniffer/5g-sniffer"
TIMEOUT_DURATION="8"
VERBOSE=0

# Timing variables
START_TIME=$(date +%s)
TOTAL_TESTS=0
BEST_DCI_COUNT=0
BEST_CONFIG=""
EXCELLENT_CONFIGS=()

# Smart parameter ranges - start focused, expand continuously
# Phase 1: Known good range (quick verification)
PRB_PHASE1_MIN=25
PRB_PHASE1_MAX=35
OFFSET_PHASE1_MIN=420
OFFSET_PHASE1_MAX=430

# Phase 2: Expanded search around good areas
PRB_PHASE2_MIN=15
PRB_PHASE2_MAX=50
OFFSET_PHASE2_MIN=400
OFFSET_PHASE2_MAX=450

# Phase 3: Very wide search
PRB_PHASE3_MIN=1
PRB_PHASE3_MAX=100
OFFSET_PHASE3_MIN=0
OFFSET_PHASE3_MAX=1000

print_banner() {
    echo ""
    echo "    ╔═══════════════════════════════════════════════════════════════════╗"
    echo "    ║     ███████╗ ██████╗     ███████╗ ██████╗ █████╗ ███╗   ██╗     ║"
    echo "    ║     ██╔════╝██╔════╝     ██╔════╝██╔════╝██╔══██╗████╗  ██║     ║"
    echo "    ║     ███████╗██║  ███╗    ███████╗██║     ███████║██╔██╗ ██║     ║"
    echo "    ║     ╚════██║██║   ██║    ╚════██║██║     ██╔══██║██║╚██╗██║     ║"
    echo "    ║     ███████║╚██████╔╝    ███████║╚██████╗██║  ██║██║ ╚████║     ║"
    echo "    ║     ╚══════╝ ╚═════╝     ╚══════╝ ╚═════╝╚═╝  ╚═╝╚═╝  ╚═══╝     ║"
    echo "    ║              CONTINUOUS FOCUSED PARAMETER SCANNER                ║"
    echo "    ╚═══════════════════════════════════════════════════════════════════╝"
    echo "                   Version 3.0.0 - Smart Continuous Mode"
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

# Format duration in human-readable format
format_duration() {
    local seconds=$1
    local hours=$((seconds / 3600))
    local minutes=$(((seconds % 3600) / 60))
    local secs=$((seconds % 60))
    
    if [[ $hours -gt 0 ]]; then
        printf "%dh %dm %ds" $hours $minutes $secs
    elif [[ $minutes -gt 0 ]]; then
        printf "%dm %ds" $minutes $secs
    else
        printf "%ds" $secs
    fi
}

# Progress bar with timing information
progress_bar() {
    local current=$1
    local total=$2
    local phase=$3
    local width=40
    
    if [[ $total -eq 0 ]]; then
        return
    fi
    
    local current_time=$(date +%s)
    local elapsed=$((current_time - START_TIME))
    local percent=$((current * 100 / total))
    local filled=$((current * width / total))
    local empty=$((width - filled))
    
    # Calculate time estimates
    local time_per_test=0
    local eta_seconds=0
    if [[ $current -gt 0 ]]; then
        time_per_test=$((elapsed * 1000 / current))  # milliseconds per test
        eta_seconds=$(((total - current) * elapsed / current))
    fi
    
    printf "\r${CYAN}Phase $phase: [${GREEN}"
    printf "%*s" $filled | tr ' ' '='
    printf "${RESET}"
    printf "%*s" $empty
    printf "${CYAN}] %d%% (%d/%d)${RESET}" $percent $current $total
    
    # Add timing information
    local elapsed_str=$(format_duration $elapsed)
    if [[ $eta_seconds -gt 0 ]] && [[ $eta_seconds -lt 86400 ]]; then  # Only show ETA if less than 1 day
        local eta_str=$(format_duration $eta_seconds)
        printf " | %s | ETA: %s" "$elapsed_str" "$eta_str"
    else
        printf " | %s" "$elapsed_str"
    fi
}

# Print timing and discovery statistics
print_stats() {
    local current_time=$(date +%s)
    local elapsed=$((current_time - START_TIME))
    local tests_per_second=0
    
    if [[ $elapsed -gt 0 ]]; then
        tests_per_second=$((TOTAL_TESTS * 100 / elapsed))  # scaled by 100 for precision
    fi
    
    echo ""
    echo "╔════════════════════════════════════════════════════════════════╗"
    echo "║                     CURRENT STATISTICS                        ║"
    echo "╚════════════════════════════════════════════════════════════════╝"
    echo "Runtime:        $(format_duration $elapsed)"
    echo "Tests run:      $TOTAL_TESTS"
    echo "Speed:          $((tests_per_second / 100)).$((tests_per_second % 100)) tests/sec"
    echo "Best result:    $BEST_DCI_COUNT DCI detections"
    if [[ -n "$BEST_CONFIG" ]]; then
        echo "Best config:    $BEST_CONFIG"
    fi
    echo "Excellent configs found: ${#EXCELLENT_CONFIGS[@]}"
    if [[ ${#EXCELLENT_CONFIGS[@]} -gt 0 ]]; then
        echo "Excellent configs:"
        for config in "${EXCELLENT_CONFIGS[@]}"; do
            echo "    $config"
        done
    fi
    echo ""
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

# Run a search phase
run_phase() {
    local phase_name="$1"
    local phase_num="$2"
    local prb_min="$3"
    local prb_max="$4"
    local offset_min="$5"
    local offset_max="$6"
    
    print_section "PHASE $phase_num: $phase_name"
    log_message "INFO" "PRB range: $prb_min-$prb_max ($(($prb_max - $prb_min + 1)) values)"
    log_message "INFO" "Offset range: $offset_min-$offset_max ($(($offset_max - $offset_min + 1)) values)"
    
    local phase_tests=0
    local total_phase_tests=$(((prb_max - prb_min + 1) * (offset_max - offset_min + 1)))
    local phase_successes=0
    
    echo "Phase $phase_num will run $total_phase_tests tests..."
    echo ""
    
    # Loop through PRB values
    for num_prbs in $(seq $prb_min $prb_max); do
        update_toml_value "num_prbs" "$num_prbs"
        
        # Loop through offset values
        for subcarrier_offset in $(seq $offset_min $offset_max); do
            ((phase_tests++))
            ((TOTAL_TESTS++))
            update_toml_value "subcarrier_offset" "$subcarrier_offset"
            
            # Show progress every 25 tests in focused phases, 100 in wide phases
            local progress_interval=25
            if [[ $phase_num -eq 3 ]]; then
                progress_interval=100
            fi
            
            if (( phase_tests % progress_interval == 0 )); then
                progress_bar $phase_tests $total_phase_tests $phase_num
            fi
            
            # Print stats every 500 tests
            if (( TOTAL_TESTS % 500 == 0 )); then
                echo ""
                print_stats
                echo ""
            fi
            
            # Ensure previous processes are killed
            cleanup_processes
            
            # Run the sniffer and capture output
            local output=$(timeout "$TIMEOUT_DURATION" "$SNIFFER_BIN" "$CONFIG_FILE" 2>&1 || true)
            
            # Count detections
            local dci_count=$(echo "$output" | grep -c "Found DCI" 2>/dev/null || echo "0")
            local mib_count=$(echo "$output" | grep -c "Got MIB" 2>/dev/null || echo "0")
            
            # Ensure variables are numbers
            [[ ! "$dci_count" =~ ^[0-9]+$ ]] && dci_count=0
            [[ ! "$mib_count" =~ ^[0-9]+$ ]] && mib_count=0
            
            # Track best result
            if [[ $dci_count -gt $BEST_DCI_COUNT ]]; then
                BEST_DCI_COUNT=$dci_count
                BEST_CONFIG="PRBs=$num_prbs, Offset=$subcarrier_offset"
            fi
            
            # Quality thresholds
            local excellent_threshold=200
            local great_threshold=100
            local good_threshold=50
            local basic_threshold=10
            
            # Report findings
            if [[ $dci_count -ge $excellent_threshold ]]; then
                ((phase_successes++))
                EXCELLENT_CONFIGS+=("PRBs=$num_prbs, Offset=$subcarrier_offset: $dci_count DCI")
                echo ""
                echo ""
                log_message "SUCCESS" "🏆 EXCELLENT! $dci_count DCI detections at PRBs=$num_prbs, Offset=$subcarrier_offset"
                
                # Extract correlation info
                local max_corr=$(echo "$output" | grep -oP "correlation is \K[0-9.]+" | sort -rn | head -1 || echo "N/A")
                if [[ "$max_corr" != "N/A" ]]; then
                    echo "    Max Correlation: $max_corr"
                fi
                echo "    Continuing to find more excellent configs..."
                echo ""
                
            elif [[ $dci_count -ge $great_threshold ]]; then
                ((phase_successes++))
                echo ""
                log_message "SUCCESS" "🎯 GREAT! $dci_count DCI detections at PRBs=$num_prbs, Offset=$subcarrier_offset"
                
            elif [[ $dci_count -ge $good_threshold ]]; then
                ((phase_successes++))
                if (( phase_tests % 10 == 0 )); then
                    log_message "SUCCESS" "Good: $dci_count DCI at PRBs=$num_prbs, Offset=$subcarrier_offset"
                fi
                
            elif [[ $dci_count -ge $basic_threshold ]]; then
                if (( phase_tests % 50 == 0 )); then
                    log_message "INFO" "Basic: $dci_count DCI at PRBs=$num_prbs, Offset=$subcarrier_offset"
                fi
            fi
            
            cleanup_processes
        done
    done
    
    # Phase completion
    progress_bar $phase_tests $total_phase_tests $phase_num
    echo ""
    echo ""
    
    log_message "SUCCESS" "Phase $phase_num completed: $phase_tests tests, $phase_successes successes"
    print_stats
}

main() {
    print_banner
    validate_setup
    
    print_section "CONTINUOUS MULTI-PHASE PARAMETER SCANNING"
    log_message "WARN" "This will run continuously through multiple phases until stopped with Ctrl+C"
    log_message "INFO" "Phase 1: Quick verification of known good range"
    log_message "INFO" "Phase 2: Expanded search around promising areas"  
    log_message "INFO" "Phase 3: Exhaustive wide-range search"
    echo ""
    echo "Starting in 3 seconds..."
    sleep 3
    echo ""
    
    # Phase 1: Quick verification
    run_phase "Quick Verification" 1 $PRB_PHASE1_MIN $PRB_PHASE1_MAX $OFFSET_PHASE1_MIN $OFFSET_PHASE1_MAX
    
    # Phase 2: Expanded search
    echo ""
    log_message "INFO" "Moving to Phase 2: Expanded search"
    sleep 2
    run_phase "Expanded Search" 2 $PRB_PHASE2_MIN $PRB_PHASE2_MAX $OFFSET_PHASE2_MIN $OFFSET_PHASE2_MAX
    
    # Phase 3: Exhaustive search
    echo ""
    log_message "INFO" "Moving to Phase 3: Exhaustive search"
    sleep 2
    run_phase "Exhaustive Search" 3 $PRB_PHASE3_MIN $PRB_PHASE3_MAX $OFFSET_PHASE3_MIN $OFFSET_PHASE3_MAX
    
    print_section "ALL PHASES COMPLETE"
    echo ""
    echo "╔════════════════════════════════════════════════════════════════╗"
    echo "║                    FINAL COMPREHENSIVE RESULTS                 ║"
    echo "╚════════════════════════════════════════════════════════════════╝"
    print_stats
    echo ""
    echo "All phases completed: $(date)"
    echo "═══════════════════════════════════════════════════════════════"
    
    cleanup_processes
}

# Handle Ctrl+C gracefully with comprehensive stats
trap 'echo -e "\n${YELLOW}[!]${RESET} Scan interrupted by user"; echo ""; print_stats; echo ""; cleanup_processes; exit 130' INT

# Set verbose mode if requested
if [[ "$1" == "-v" ]] || [[ "$1" == "--verbose" ]]; then
    VERBOSE=1
    shift
fi

# Run main function
main "$@"
