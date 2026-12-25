cuda_bin_dir="/usr/local/cuda/bin";
if [ -d "${cuda_bin_dir}" ] && [[ ! "${PATH}" =~ "${cuda_bin_dir}" ]]; then
  export PATH="${cuda_bin_dir}:${PATH}";
fi

arch="$(uname -m 2>/dev/null || arch 2>/dev/null || echo "x86_64")";
cuda_lib_dir="/usr/local/cuda/targets/${arch}-linux/lib";
if [ ! -d "${cuda_lib_dir}" ] && [ -d "/usr/local/cuda/lib64" ]; then
  cuda_lib_dir="/usr/local/cuda/lib64";
fi

if [ -d "${cuda_lib_dir}" ] && [[ ! "${LD_LIBRARY_PATH:-}" =~ "${cuda_lib_dir}" ]]; then
  export LD_LIBRARY_PATH="${cuda_lib_dir}${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}";
fi

if [ -d "/usr/local/cuda" ]; then
  export CUDA_HOME="${CUDA_HOME:-"/usr/local/cuda"}";
  export CUDA_PATH="${CUDA_PATH:-"/usr/local/cuda"}";
fi

return 0 2>/dev/null || :;
