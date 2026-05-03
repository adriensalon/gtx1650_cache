cmake_minimum_required(VERSION 3.24)
project(gtx1650_cache LANGUAGES CXX CUDA)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(CMAKE_CUDA_STANDARD 17)
set(CMAKE_CUDA_STANDARD_REQUIRED ON)
set(CMAKE_CUDA_EXTENSIONS OFF)

# GTX 1650 is Turing = SM 75
set(CMAKE_CUDA_ARCHITECTURES 75)

# matplotplusplus
set(MATPLOTPP_BUILD_EXAMPLES OFF)
set(MATPLOTPP_BUILD_TESTS OFF)
set(MATPLOTPP_BUILD_INSTALLER OFF)
set(MATPLOTPP_BUILD_PACKAGE OFF)
set(MATPLOTPP_BUILD_WITH_PEDANTIC_WARNINGS OFF)
set(MATPLOTPP_BUILD_SHARED_LIBS OFF)
set(MATPLOTPP_BUILD_WITH_SANITIZERS OFF)
add_subdirectory("external/matplotplusplus")

# gtx1650_cache
set(gtx1650_cache_sources
	"source/run.cu"
	"source/plot.cpp"
	"source/main.cpp")
add_executable(gtx1650_cache ${gtx1650_cache_sources})
target_link_libraries(gtx1650_cache PRIVATE matplot)
target_include_directories(gtx1650_cache PRIVATE "include")
