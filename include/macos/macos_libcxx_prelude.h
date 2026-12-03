// Force-included into C++ and Objective-C++ sources on macOS.
//
// Newer libc++ releases include many standard headers indirectly; the libc++
// in Xcode 13 (the newest Xcode on macOS 11 Big Sur) does not. Some pinned
// third-party sources (for example RT64's plume Metal backend and RecompFrontend) rely on those
// indirect includes. Including the headers up front keeps the pinned checkouts
// unmodified, so upstream updates stay a plain copy.
#pragma once

#ifdef __cplusplus
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstring>
#include <fstream>
#include <functional>
#include <list>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <set>
#include <sstream>
#include <string>
#include <thread>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>
#if __cplusplus >= 202002L
// Defaulted operator<=> (used by N64ModernRuntime) needs std::strong_ordering.
#include <compare>
#endif
#endif
