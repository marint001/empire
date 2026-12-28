// Share work over all CPU cores: `work(begin, end, part)` is called for pieces
// of `grain` things each, several at the same time. The rule for `work`: read
// what is shared, write only to what belongs to its own things or its own
// part. The pieces are always the same, however many cores there are, so
// results put together in the order of the parts are always the same too.
#pragma once

#include <godot_cpp/classes/worker_thread_pool.hpp>

#include <algorithm>

namespace empire {

inline int parts_of(int count, int grain) { return (count + grain - 1) / grain; }

template <typename Work>
void in_parallel(int count, int grain, const Work &work) {
	const int parts = parts_of(count, grain);
	if (parts <= 1) {
		if (count > 0) {
			work(0, count, 0);
		}
		return;
	}
	struct Job {
		const Work &work;
		int count, grain;
		static void run(void *data, uint32_t part) {
			const Job *job = static_cast<const Job *>(data);
			const int begin = (int)part * job->grain;
			job->work(begin, std::min(begin + job->grain, job->count), (int)part);
		}
	} job{ work, count, grain };
	godot::WorkerThreadPool *pool = godot::WorkerThreadPool::get_singleton();
	const int64_t group = pool->add_native_group_task(&Job::run, &job, parts, -1, true);
	pool->wait_for_group_task_completion(group);
}

} // namespace empire
