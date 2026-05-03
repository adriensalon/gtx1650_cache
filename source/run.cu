#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <fstream>
#include <functional>
#include <iostream>
#include <numeric>
#include <random>
#include <vector>

#include <cuda_runtime.h>

constexpr size_t config_buffer_mib = 64;
constexpr int config_repetitions = 3;

__device__ __forceinline__ uint32_t load_ca_u32(const uint32_t* ptr)
{
    uint32_t _value;
    asm volatile("ld.global.ca.u32 %0, [%1];" : "=r"(_value) : "l"(ptr));
    return _value;
}

__device__ __forceinline__ uint32_t load_cg_u32(const uint32_t* ptr)
{
    uint32_t _value;
    asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(_value) : "l"(ptr));
    return _value;
}

__global__ void chase_ca_kernel(const uint32_t* __restrict__ next, uint32_t start, int iterations, uint32_t* sink)
{
    uint32_t _index = start;
    for (int _iteration_index = 0; _iteration_index < iterations; ++_iteration_index) {
        _index = load_ca_u32(next + _index);
    }
    sink[0] = _index;
}

__global__ void chase_cg_kernel(const uint32_t* __restrict__ next, uint32_t start, int iterations, uint32_t* sink)
{
    uint32_t _index = start;
    for (int _iteration_index = 0; _iteration_index < iterations; ++_iteration_index) {
        _index = load_cg_u32(next + _index);
    }
    sink[0] = _index;
}

#define CHECK_CUDA(x) do {                                      	\
    cudaError_t _error = (x);                                      	\
    if (_error != cudaSuccess) {                                   	\
        std::cerr << "CUDA error at " << __FILE__ << ":"        	\
                  << __LINE__ << " -> "                         	\
                  << cudaGetErrorString(_error) << std::endl;      	\
        std::exit(1);                                           	\
    }                                                           	\
} while (0)

static float time_kernel(const std::function<void()>& launch)
{
    cudaEvent_t _start_event = {};
	cudaEvent_t _stop_event = {};
    CHECK_CUDA(cudaEventCreate(&_start_event));
    CHECK_CUDA(cudaEventCreate(&_stop_event));
    CHECK_CUDA(cudaEventRecord(_start_event));
    launch();
    CHECK_CUDA(cudaGetLastError());
    CHECK_CUDA(cudaEventRecord(_stop_event));
    CHECK_CUDA(cudaEventSynchronize(_stop_event));
    float _milliseconds = 0.f;
    CHECK_CUDA(cudaEventElapsedTime(&_milliseconds, _start_event, _stop_event));
    CHECK_CUDA(cudaEventDestroy(_start_event));
    CHECK_CUDA(cudaEventDestroy(_stop_event));
    return _milliseconds;
}

static std::vector<uint32_t> build_random_cycle(uint32_t region_words, uint32_t seed)
{
    std::vector<uint32_t> _order(region_words);
    std::iota(_order.begin(), _order.end(), 0u);
    std::mt19937 _random(seed);
    std::shuffle(_order.begin(), _order.end(), _random);
    std::vector<uint32_t> _next(region_words, 0);
    for (uint32_t _index = 0; _index + 1 < region_words; ++_index) {
        _next[_order[_index]] = _order[_index + 1];
    }
    _next[_order.back()] = _order.front();
    return _next;
}

static std::vector<size_t> make_adaptive_regions()
{
    std::vector<size_t> _regions;
    for (size_t _x = 4 * 1024; _x <= 64ull * 1024ull * 1024ull; _x *= 2){
        _regions.push_back(_x);
	}
    for (size_t _x = 16 * 1024; _x <= 256 * 1024; _x += 4 * 1024){
        _regions.push_back(_x);
	}
    for (size_t _x = 512 * 1024; _x <= 8ull * 1024ull * 1024ull; _x += 256 * 1024){
        _regions.push_back(_x);
	}
    std::sort(_regions.begin(), _regions.end());
    _regions.erase(std::unique(_regions.begin(), _regions.end()), _regions.end());
    return _regions;
}

static int iterations_for_region(size_t region_bytes)
{
    if (region_bytes < 256 * 1024) {
		return 1 << 20;
	}
    if (region_bytes < 2ull * 1024 * 1024) {
		return 1 << 19;
	}
    if (region_bytes < 16ull * 1024 * 1024) {
		return 1 << 18;
	}
    return 1 << 17;
}

void run()
{
	constexpr size_t _buffer_bytes = config_buffer_mib * 1024ull * 1024ull;
	constexpr size_t _buffer_words = _buffer_bytes / sizeof(uint32_t);

    uint32_t* _dnext = nullptr;
    uint32_t* _dsink = nullptr;
    CHECK_CUDA(cudaMalloc(&_dnext, _buffer_bytes));
    CHECK_CUDA(cudaMalloc(&_dsink, sizeof(uint32_t)));
    CHECK_CUDA(cudaMemset(_dnext, 0, _buffer_bytes));
    CHECK_CUDA(cudaMemset(_dsink, 0, sizeof(uint32_t)));
    std::ofstream _csv_fstream("output.csv");
    _csv_fstream << "mode,region_bytes,region_words,rep,iterations,ms,ns_per_load\n";
    
	const std::vector<size_t> _regions = make_adaptive_regions();
	for (size_t _region_bytes : _regions)
    {
        uint32_t _region_words = static_cast<uint32_t>(_region_bytes / sizeof(uint32_t));
        if (_region_words >= _buffer_words) {
            continue;
        }
        int _iterations = iterations_for_region(_region_bytes);
        std::cout << "Region: " << (_region_bytes / 1024) << " KiB\n";

        for (int _repetition_index = 0; _repetition_index < config_repetitions; ++_repetition_index) {
            std::vector<std::seed_seq::result_type> _host_next = build_random_cycle(_region_words, 12345u + _repetition_index * 99991u + static_cast<uint32_t>(_region_words));
            CHECK_CUDA(cudaMemcpy(_dnext, _host_next.data(), _region_words * sizeof(uint32_t), cudaMemcpyHostToDevice));

			// .ca path
            {
                float _milliseconds = time_kernel([&]() {
                    chase_ca_kernel<<<1, 1>>>(_dnext, 0, _iterations, _dsink);
                });
                double _nanoseconds = static_cast<double>(_milliseconds) * 1.0e6 / static_cast<double>(_iterations);
                _csv_fstream << "ca,"
                    << _region_bytes << ","
                    << _region_words << ","
                    << _repetition_index << ","
                    << _iterations << ","
                    << _milliseconds << ","
                    << _nanoseconds << "\n";
            }

			// .cg path
            {
                float _milliseconds = time_kernel([&]() {
                    chase_cg_kernel<<<1, 1>>>(_dnext, 0, _iterations, _dsink);
                });
                double _nanoseconds = static_cast<double>(_milliseconds) * 1.0e6 / static_cast<double>(_iterations);
                _csv_fstream << "cg,"
                    << _region_bytes << ","
                    << _region_words << ","
                    << _repetition_index << ","
                    << _iterations << ","
                    << _milliseconds << ","
                    << _nanoseconds << "\n";
            }
        }
    }

    _csv_fstream.close();
    CHECK_CUDA(cudaFree(_dnext));
    CHECK_CUDA(cudaFree(_dsink));
}
