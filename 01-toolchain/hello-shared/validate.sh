export CROSS_COMPILE=aarch64-linux-
export PATH=/mnt/ssd/rt-work/aarch64--glibc--stable-2024.05-1/bin:$PATH
{
	printf 'CROSS_COMPILE+%s\n' "$CROSS_COMPILE"
	"${CROSS_COMPILE}gcc" --version &&
	make clean &&
	make
} 2>&1 | tee build.log
build_status=${PIPESTATUS[0]}
printf 'Build exit status: %d\n' "$build_status" | tee -a build.log
