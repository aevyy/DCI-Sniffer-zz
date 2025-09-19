#include "influx_client.h"
#include "../hdr/influxdb.hpp"
#include <iostream>
#include <string>
#include <sstream>
#include <time.h>
#include <cstdio>
#include <mutex>

// Global mutex to prevent concurrent writes
static std::mutex influx_write_mutex;
static int total_writes_attempted = 0;
static int total_writes_successful = 0;
static int total_writes_failed = 0;

DCIInfluxClient::DCIInfluxClient(std::string &influxdb_url,
                                 uint32_t    &influxdb_port,
                                 std::string &influxdb_org,
                                 std::string &influxdb_token,
                                 std::string &influxdb_bucket,
                                 std::string &identifier)
    : server_info_(influxdb_url, influxdb_port, influxdb_bucket, "", "",
                   "ns", influxdb_token),
      sniffer_id_(identifier) {

    init_success_ = true;
    std::cout << "InfluxDB Client: " << influxdb_url << ":" << influxdb_port 
              << " -> " << influxdb_bucket << std::endl;
}

void DCIInfluxClient::write_dci_metrics(int rnti, int al, double correlation,
                                        int bits_size,
                                        const std::string &binary_dci) {
    std::lock_guard<std::mutex> lock(influx_write_mutex);
    total_writes_attempted++;

    if (!init_success_) {
        total_writes_failed++;
        return;
    }
    
    std::ostringstream line;
    line << "dci_metrics,sniffer_id=" << sniffer_id_ << ",rnti=" << rnti << ",aggregation_level=" << al
         << " correlation=" << correlation << ",bits_size=" << bits_size 
         << ",binary_dci=\"" << binary_dci << "\" " << get_epoch_time_nsec();
    
    // Execute curl command
    std::ostringstream cmd;
    cmd << "curl -s -XPOST \"" << server_info_.host_ << ":" << server_info_.port_ 
        << "/api/v2/write?bucket=" << server_info_.db_ << "&org=MSU&precision=ns\" "
        << "-H \"Authorization: Token " << server_info_.token_ << "\" "
        << "-d '" << line.str() << "' >/dev/null 2>&1";
    
    int result = system(cmd.str().c_str());
    
    if (result == 0) {
        total_writes_successful++;
        std::cout << "INFLUXDB SUCCESS" << std::endl;
    } else {
        total_writes_failed++;
    }
}

unsigned long long DCIInfluxClient::get_epoch_time_nsec() {
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    return (unsigned long long)ts.tv_sec * 1000000000 + ts.tv_nsec;
}
