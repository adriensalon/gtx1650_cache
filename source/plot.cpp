#include <algorithm>
#include <fstream>
#include <iostream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

#include <matplot/matplot.h>

using csv_row = std::map<std::string, std::string>;

static std::vector<csv_row> read_csv_string(const std::string& path)
{
    std::ifstream _csv_fstream(path);
    std::vector<csv_row> _csv_rows;
    if (!_csv_fstream) {
        std::cerr << "Failed to open " << path << "\n";
        return _csv_rows;
    }

    std::string _csv_line;
    std::getline(_csv_fstream, _csv_line); // skip header
    std::vector<std::string> _csv_headers;
    {
        std::stringstream _line_sstream(_csv_line);
        std::string _csv_cell;
        while (std::getline(_line_sstream, _csv_cell, ',')) {
            _csv_headers.push_back(_csv_cell);
        }
    }

    while (std::getline(_csv_fstream, _csv_line)) {
        if (_csv_line.empty()) {
            continue;
        }
        std::stringstream _line_sstream(_csv_line);
        std::string _csv_cell;
        csv_row _csv_row;
        for (size_t i = 0; i < _csv_headers.size(); ++i) {
            if (!std::getline(_line_sstream, _csv_cell, ',')) {
                break;
            }
            _csv_row[_csv_headers[i]] = _csv_cell;
        }
        _csv_rows.push_back(_csv_row);
    }

    return _csv_rows;
}

static double compute_mean(const std::vector<double>& values)
{
    double _computed = 0.0;
    for (double _value : values) {
        _computed += _value;
    }
    return values.empty() ? 0.0 : _computed / values.size();
}

void plot()
{
    std::vector<csv_row> _csv_rows = read_csv_string("output.csv");
    std::map<std::string, std::map<int, std::vector<double>>> _csv_data;
    for (const csv_row& _csv_row : _csv_rows) {
        std::string _mode = _csv_row.at("mode");
        int _region = std::stoi(_csv_row.at("region_bytes"));
        double _nanoseconds = std::stod(_csv_row.at("ns_per_load"));
        _csv_data[_mode][_region].push_back(_nanoseconds);
    }

    std::vector<double> _pldata_x_kb;
    std::vector<double> _pldata_yca;
    std::vector<double> _pldata_ycg;
    for (const auto& [_region, _values] : _csv_data["ca"]) {
        auto _cg_iterator = _csv_data["cg"].find(_region);
        if (_cg_iterator == _csv_data["cg"].end()) {
            continue;
        }
        _pldata_x_kb.push_back(static_cast<double>(_region) / 1024.0);
        _pldata_yca.push_back(compute_mean(_values));
        _pldata_ycg.push_back(compute_mean(_cg_iterator->second));
    }
    matplot::figure(true);
    matplot::loglog(_pldata_x_kb, _pldata_yca, "-o")->display_name(".ca pointer chase");
    matplot::hold(matplot::on);
    matplot::loglog(_pldata_x_kb, _pldata_ycg, "-o")->display_name(".cg pointer chase");
    matplot::xlabel("Working set (KiB)");
    matplot::ylabel("ns / dependent load");
    matplot::title("Pointer-chase cache capacity probe");
    matplot::legend();
    matplot::grid(matplot::on);
    matplot::save("output.png");

    std::cout << "Saved output.png\n";
}