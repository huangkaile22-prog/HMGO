cmake_minimum_required(VERSION 3.16)
project(hmgo)
set(CMAKE_CXX_STANDARD 17)
file(GLOB SRC kata/core/*.cpp kata/game/*.cpp kata/search/*.cpp)
list(FILTER SRC EXCLUDE REGEX "(win_rocm|threadtest|mainargs|asyncbot|commandloop).*cpp$")
add_library(entry SHARED bridge.cpp kata/program/playutils.cpp ${SRC}
 kata/neuralnet/eigenbackend.cpp kata/neuralnet/nninputs.cpp kata/neuralnet/sgfmetadata.cpp
 kata/neuralnet/modelversion.cpp kata/neuralnet/nneval.cpp kata/neuralnet/desc.cpp kata/neuralnet/debugprint.cpp
 kata/dataio/sgf.cpp kata/dataio/homedata.cpp kata/dataio/files.cpp kata/dataio/loadmodel.cpp)
target_include_directories(entry PRIVATE kata kata/external kata/external/filesystem-1.5.8/include eigen-3.4.0)
target_compile_definitions(entry PRIVATE USE_EIGEN_BACKEND NO_LIBZIP NDEBUG)
target_compile_options(entry PRIVATE -fvisibility=hidden -ffunction-sections -fdata-sections -O3 -g0 -fexceptions -frtti -ffp-contract=fast)
target_link_libraries(entry PUBLIC libace_napi.z.so libz.so)
target_link_options(entry PRIVATE -Wl,--gc-sections)
