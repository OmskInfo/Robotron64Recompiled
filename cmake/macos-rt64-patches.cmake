# cmake/macos-rt64-patches.cmake -- macOS only. Included from CMakeLists.txt right after
# add_subdirectory(rt64), where the `plume` and `rt64` targets exist.
#
# Compiles PATCHED COPIES of two RT64 sources into the build tree instead of the originals, so
# lib/rt64 itself stays a clean copy of upstream. Every patch is a literal text replacement whose
# "old" text must be found, or configuration stops with an error naming the patch -- so an RT64
# update that moves the code cannot silently drop a fix.
#
# Origin: the fixes that made the Tetrisphere recomp (OmskInfo/Blocksphere, branch macos-port) and
# then Beetle Adventure Racing (OmskInfo/beetle-adventure-racing-recomp, branch macos-port,
# cmake/macos-rt64-patches.cmake) run on an Intel Mac under macOS 11 Big Sur. Ported here on
# 2026-12-03 against this repository's RT64 pin (rt64 d9817c68, plume d890ac89):
#   * 1-21 matched unchanged.
#   * 22-28 (seven Metal over-releases behind Beetle's quit crash) are dropped: this plume already
#     retains every one of those objects (functionName, debugName, the command list's command buffer,
#     the blit and resolve encoders, the preferred device) and no longer releases the texture-buffer
#     descriptor, so applying them would retain twice. Numbers 22-28 are left unused on purpose so
#     the numbering still matches Beetle's file.
#   * 29 now uses plume's own condition for "the argument encoder writes this set"
#     (!useArgumentBuffersTier2 || !useDirectBufferAddresses); 30 is re-anchored on that condition.
#     On macOS 11, patch 1 turns Tier 2 off, so both forms behave the same there.
# None of this has been measured on Robotron 64 yet; see docs/BUILD_MACOS.md.
#
# Runtime switches (environment variables) that undo or probe the workarounds:
#   RT64_NO_DUAL_SOURCE_WORKAROUND=1   3D depth workaround off (rt64_raster_shader.cpp)
#   PLUME_NO_EMPTY_CLEAR_WORKAROUND=1  clear-only-pass workaround off
#   PLUME_DEBUG_DEPTH=1                print depth diagnostics (include/macos/plume_depth_debug.h)
#   PLUME_FORCE_DEPTH_CLIP, PLUME_DEPTH_ALWAYS, PLUME_DEPTH_CLEAR_HALF, PLUME_BLEND_ONE_ZERO,
#   PLUME_SKIP_DEPTH_DRAWS, PLUME_FORCE_CLEAR_DSS   experiments, see plume_depth_debug.h

set(RT64_ROOT "${ROBOTRON_LIB_DIR}/rt64")

# Compile a patched copy of plume's Metal backend for older macOS,
# keeping the pinned RT64 checkout unmodified:
# 1. plume enables argument-buffer Tier 2 whenever the GPU reports it,
#    but that path calls gpuResourceID, which exists only on macOS 13+.
# 2. Timestamp query results are read with NSData mutableBytes.
# 3. Partial clears bind their own pipeline and depth state, then
#    restore the state cache, so the next draw skips rebinding its
#    pipeline and depth state and renders without depth testing.
# 4. A pipeline without depth bias leaves its depth-bias fields
#    uninitialized, so draws can get a garbage bias that pushes every
#    fragment to the same clamped depth and defeats depth testing.
set(PLUME_METAL_ORIGINAL "${RT64_ROOT}/src/contrib/plume/plume_metal.cpp")
set(PLUME_METAL_PATCHED "${CMAKE_BINARY_DIR}/plume-macos/plume_metal.cpp")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${PLUME_METAL_ORIGINAL}")
file(READ "${PLUME_METAL_ORIGINAL}" PLUME_METAL_SOURCE)
# Each OLD text must occur in the pinned source; all copies are replaced.
set(PLUME_PATCH_OLD_1
    "useArgumentBuffersTier2 = mtl->argumentBuffersSupport() == MTL::ArgumentBuffersTier2;")
set(PLUME_PATCH_NEW_1
    "useArgumentBuffersTier2 = osVersion.majorVersion >= 13 && mtl->argumentBuffersSupport() == MTL::ArgumentBuffersTier2;")
# resolveCounterRange can return an immutable NSData (e.g. on Big Sur),
# which has no mutableBytes; read it through CoreFoundation instead and
# never copy more than it holds.
set(PLUME_PATCH_OLD_2
    "std::memcpy(results.data(), data->mutableBytes(), results.size() * sizeof(uint64_t));")
set(PLUME_PATCH_NEW_2
    "std::fill(results.begin(), results.end(), 0); if (data != nullptr) { const CFDataRef cfData = reinterpret_cast<CFDataRef>(data); const size_t available = size_t(CFDataGetLength(cfData)); std::memcpy(results.data(), CFDataGetBytePtr(cfData), std::min(available, results.size() * sizeof(uint64_t))); }")
# After a partial clear, forget what the encoder had bound so the next
# draw binds its own pipeline, depth state, viewport and scissor again.
set(PLUME_PATCH_OLD_3
    "stateCache = previousCache;")
set(PLUME_PATCH_NEW_3
    "stateCache = previousCache; stateCache.lastPipelineState = nullptr; stateCache.lastDepthStencilState = nullptr; stateCache.lastCullMode = MTL::CullModeNone; stateCache.lastDepthBias = 0.0f; stateCache.lastDepthBiasClamp = 0.0f; stateCache.lastSlopeScaledDepthBias = 0.0f; stateCache.lastViewports.clear(); stateCache.lastScissors.clear();")
set(PLUME_PATCH_OLD_4
    "state.cullMode = mapCullMode(desc.cullMode);")
set(PLUME_PATCH_NEW_4
    "state.depthBiasConstantFactor = 0.0f; state.depthBiasClamp = 0.0f; state.depthBiasSlopeFactor = 0.0f; state.dynamicDepthBiasEnabled = false; state.cullMode = mapCullMode(desc.cullMode);")
# 5-10. Optional depth diagnostics (include/macos/plume_depth_debug.h),
# printed only when the PLUME_DEBUG_DEPTH environment variable is set.
set(PLUME_PATCH_OLD_5
    "state.stencilReference = desc.stencilEnabled ? desc.stencilReference : 0;")
set(PLUME_PATCH_NEW_5
    "state.stencilReference = desc.stencilEnabled ? desc.stencilReference : 0; PLUME_DEPTH_DEBUG_PIPELINE()")
set(PLUME_PATCH_OLD_6
    "activeRenderEncoder = mtl->renderCommandEncoder(renderDescriptor);")
set(PLUME_PATCH_NEW_6
    "PLUME_DEPTH_DEBUG_ENCODER() activeRenderEncoder = mtl->renderCommandEncoder(renderDescriptor);")
set(PLUME_PATCH_OLD_7
    "activeRenderEncoder->setDepthBias(newDepthBias, newSlopeScale, newClamp);")
set(PLUME_PATCH_NEW_7
    "PLUME_DEPTH_DEBUG_BIAS() activeRenderEncoder->setDepthBias(newDepthBias, newSlopeScale, newClamp);")
set(PLUME_PATCH_OLD_8
    "activeRenderEncoder->setViewports(viewportVector.data(), viewportVector.size());")
set(PLUME_PATCH_NEW_8
    "PLUME_DEPTH_DEBUG_VIEWPORT() activeRenderEncoder->setViewports(viewportVector.data(), viewportVector.size());")
set(PLUME_PATCH_OLD_9
    "activeRenderEncoder->setDepthStencilState(activeRenderState->depthStencilState);")
set(PLUME_PATCH_NEW_9
    "PLUME_DEPTH_DEBUG_BIND() activeRenderEncoder->setDepthStencilState(activeRenderState->depthStencilState);")
set(PLUME_PATCH_OLD_10
    "activeRenderEncoder->drawIndexedPrimitives(currentPrimitiveType,")
set(PLUME_PATCH_NEW_10
    "PLUME_DEPTH_DEBUG_DRAW() activeRenderEncoder->drawIndexedPrimitives(currentPrimitiveType,")
# 11. Optional experiment: PLUME_FORCE_DEPTH_CLIP disables depth clamping.
set(PLUME_PATCH_OLD_11
    "state.depthClipMode = (desc.depthClipEnabled) ? MTL::DepthClipModeClip : MTL::DepthClipModeClamp;")
set(PLUME_PATCH_NEW_11
    "state.depthClipMode = (desc.depthClipEnabled || plumeForceDepthClip()) ? MTL::DepthClipModeClip : MTL::DepthClipModeClamp;")
# 12. Optional depth-buffer readback, printed only with PLUME_DEBUG_DEPTH.
set(PLUME_PATCH_OLD_12
    "activeRenderEncoder->endEncoding();")
set(PLUME_PATCH_NEW_12
    "activeRenderEncoder->endEncoding(); PLUME_DEPTH_DEBUG_READBACK()")
set(PLUME_PATCH_OLD_13
    "activeRenderEncoder->drawPrimitives(activeRenderState->primitiveType,")
set(PLUME_PATCH_NEW_13
    "PLUME_DEPTH_DEBUG_DRAW() activeRenderEncoder->drawPrimitives(activeRenderState->primitiveType,")
# 14. Optional experiment: PLUME_DEPTH_ALWAYS makes depth tests always pass.
set(PLUME_PATCH_OLD_14
    "depthStencilDescriptor->setDepthCompareFunction(desc.depthEnabled ? mapCompareFunction(desc.depthFunction) : MTL::CompareFunctionAlways);")
set(PLUME_PATCH_NEW_14
    "depthStencilDescriptor->setDepthCompareFunction((desc.depthEnabled && !plumeDepthAlways()) ? mapCompareFunction(desc.depthFunction) : MTL::CompareFunctionAlways);")
# 15-16. Optional experiment: PLUME_DEPTH_CLEAR_HALF clears depth to 0.5.
set(PLUME_PATCH_OLD_15
    "pendingClears.clearValues[depthIndex].depth = depthValue;")
set(PLUME_PATCH_NEW_15
    "pendingClears.clearValues[depthIndex].depth = plumeClearDepth(depthValue);")
set(PLUME_PATCH_OLD_16
    "clearDepths[j] = depthValue;")
set(PLUME_PATCH_NEW_16
    "clearDepths[j] = plumeClearDepth(depthValue);")
# 17. Include the diagnostics header after plume's own Metal includes.
set(PLUME_PATCH_OLD_17
    "#include \"plume_metal.h\"")
set(PLUME_PATCH_NEW_17
    "#include \"plume_metal.h\"\n#include <plume_depth_debug.h>")
# 18-19. Mark partial depth (Z) and colour (C) clears in the depth diagnostics.
set(PLUME_PATCH_OLD_18
    "activeRenderEncoder->pushDebugGroup(MTLSTR(\"DepthClear\"));")
set(PLUME_PATCH_NEW_18
    "PLUME_DEPTH_DEBUG_MARK('Z') activeRenderEncoder->pushDebugGroup(MTLSTR(\"DepthClear\"));")
set(PLUME_PATCH_OLD_19
    "activeRenderEncoder->pushDebugGroup(MTLSTR(\"ColorClear\"));")
set(PLUME_PATCH_NEW_19
    "PLUME_DEPTH_DEBUG_MARK('C') activeRenderEncoder->pushDebugGroup(MTLSTR(\"ColorClear\"));")
# 20. Intel driver workaround: see PLUME_BLEND_WORKAROUND in plume_depth_debug.h.
set(PLUME_PATCH_OLD_20
    "blendDescriptor->setPixelFormat(mapPixelFormat(desc.renderTargetFormat[i]));")
set(PLUME_PATCH_NEW_20
    "blendDescriptor->setPixelFormat(mapPixelFormat(desc.renderTargetFormat[i]));\n            PLUME_BLEND_WORKAROUND(blendDescriptor, blendDesc, desc)")
# 21. Intel driver workaround: see PLUME_HANDLE_PENDING_CLEARS in plume_depth_debug.h.
set(PLUME_PATCH_OLD_21
    "            return;\n        }\n\n        checkActiveRenderEncoder();\n        endActiveRenderEncoder();\n    }")
set(PLUME_PATCH_NEW_21
    "            return;\n        }\n\n        PLUME_HANDLE_PENDING_CLEARS()\n    }")
# 29-30. Tier 1 argument buffers (this Mac: macOS 11, so patch 1 keeps Tier 2 off). All descriptor
# sets with one layout share the layout's MTL::ArgumentEncoder, and an argument encoder writes into the
# buffer it was last pointed at. plume called setArgumentBuffer only in MetalDescriptorSet's constructor,
# so updating an existing set later (RT64 and the launcher UI rebind their window-sized textures after
# every resize) wrote the new texture into the most recently created set, and the intended set kept
# pointing at the freed old texture. Measured on the Mac: after any window resize, the race picture
# and the UI showed noise and blocks of recycled memory that never went away. Tier 2 writes the buffer
# directly, which is why upstream (Apple Silicon, macOS 13+) never hits this. 29 points the encoder at
# this set's buffer before every write; 30 takes the same lock in the constructor. Measured on Beetle:
# 29-30 did not stop its MSAA resize corruption (its docs/KNOWN_ISSUES.md), but they are kept because
# the encoder really was pointed at the wrong set.
set(PLUME_PATCH_OLD_29
    "            // For Tier 2, get pointer to argument buffer for direct writes\n            uint8_t *bufferPtr = nullptr;\n            if (device->useArgumentBuffersTier2) {\n                bufferPtr = static_cast<uint8_t*>(argumentBuffer.mtl->contents()) + argumentBuffer.offset;\n            }\n\n            switch (dtype) {")
set(PLUME_PATCH_NEW_29
    "            // For Tier 2, get pointer to argument buffer for direct writes\n            uint8_t *bufferPtr = nullptr;\n            if (device->useArgumentBuffersTier2) {\n                bufferPtr = static_cast<uint8_t*>(argumentBuffer.mtl->contents()) + argumentBuffer.offset;\n            }\n\n            std::unique_lock<std::mutex> plumeEncoderLock(plumeArgumentEncoderMutex(), std::defer_lock);\n            if (!device->useArgumentBuffersTier2 || !device->useDirectBufferAddresses) {\n                plumeEncoderLock.lock();\n                argumentBuffer.argumentEncoder->setArgumentBuffer(argumentBuffer.mtl, argumentBuffer.offset);\n            }\n\n            switch (dtype) {")
set(PLUME_PATCH_OLD_30
    "        if (!device->useArgumentBuffersTier2 || !device->useDirectBufferAddresses) {\n            argumentBuffer.argumentEncoder->setArgumentBuffer(argumentBuffer.mtl, argumentBuffer.offset);\n        }\n\n        bindImmutableSamplers();")
set(PLUME_PATCH_NEW_30
    "        {\n            std::unique_lock<std::mutex> plumeEncoderLock(plumeArgumentEncoderMutex(), std::defer_lock);\n            if (!device->useArgumentBuffersTier2 || !device->useDirectBufferAddresses) {\n                plumeEncoderLock.lock();\n                argumentBuffer.argumentEncoder->setArgumentBuffer(argumentBuffer.mtl, argumentBuffer.offset);\n            }\n\n            bindImmutableSamplers();\n        }")
foreach(PLUME_PATCH_INDEX 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 29 30)
    string(FIND "${PLUME_METAL_SOURCE}" "${PLUME_PATCH_OLD_${PLUME_PATCH_INDEX}}" PLUME_PATCH_AT)
    if(PLUME_PATCH_AT EQUAL -1)
        message(FATAL_ERROR "plume_metal.cpp no longer matches macOS compatibility patch ${PLUME_PATCH_INDEX}")
    endif()
    string(REPLACE "${PLUME_PATCH_OLD_${PLUME_PATCH_INDEX}}" "${PLUME_PATCH_NEW_${PLUME_PATCH_INDEX}}"
        PLUME_METAL_SOURCE "${PLUME_METAL_SOURCE}")
endforeach()
set(PLUME_METAL_SOURCE "#include <CoreFoundation/CoreFoundation.h>\n#include <algorithm>\n${PLUME_METAL_SOURCE}")
# Write via a staging file so the copy (and plume) only rebuilds on change.
file(WRITE "${PLUME_METAL_PATCHED}.staging" "${PLUME_METAL_SOURCE}")
configure_file("${PLUME_METAL_PATCHED}.staging" "${PLUME_METAL_PATCHED}" COPYONLY)
get_target_property(PLUME_SOURCES_LIST plume SOURCES)
list(TRANSFORM PLUME_SOURCES_LIST REPLACE "^plume_metal\\.cpp$" "${PLUME_METAL_PATCHED}")
list(TRANSFORM PLUME_SOURCES_LIST REPLACE "^.*/plume_metal\\.cpp$" "${PLUME_METAL_PATCHED}")
list(REMOVE_DUPLICATES PLUME_SOURCES_LIST)
list(FIND PLUME_SOURCES_LIST "${PLUME_METAL_PATCHED}" PLUME_PATCHED_INDEX)
if(PLUME_PATCHED_INDEX EQUAL -1)
    message(FATAL_ERROR "Could not substitute the patched plume_metal.cpp")
endif()
set_property(TARGET plume PROPERTY SOURCES "${PLUME_SOURCES_LIST}")
target_include_directories(plume PRIVATE "${RT64_ROOT}/src/contrib/plume" "${CMAKE_SOURCE_DIR}/include/macos")

# Patched copy of RT64's raster shader setup: Intel Mac GPU drivers
# (seen on Iris Plus, macOS 11) store no depth from a draw whose
# fragment shader has a second colour output and a discard unless the
# blending reads that second output. RT64's 3D shaders have both, but
# only blend through the second output when alpha blending. When they
# do not alpha blend, the shader sets that output to 1, so blending
# with SRC1_ALPHA / INV_SRC1_ALPHA leaves the colour unchanged and
# keeps the depth. RT64_NO_DUAL_SOURCE_WORKAROUND turns this off.
set(RT64_RASTER_ORIGINAL "${RT64_ROOT}/src/render/rt64_raster_shader.cpp")
set(RT64_RASTER_PATCHED "${CMAKE_BINARY_DIR}/rt64-macos/rt64_raster_shader.cpp")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${RT64_RASTER_ORIGINAL}")
file(READ "${RT64_RASTER_ORIGINAL}" RT64_RASTER_SOURCE)
set(RT64_RASTER_OLD "if (c.alphaBlend) {")
set(RT64_RASTER_NEW "if (c.alphaBlend || rt64MacDualSourceWorkaround()) {")
string(FIND "${RT64_RASTER_SOURCE}" "${RT64_RASTER_OLD}" RT64_RASTER_AT)
if(RT64_RASTER_AT EQUAL -1)
    message(FATAL_ERROR "rt64_raster_shader.cpp no longer matches the macOS depth workaround")
endif()
string(REPLACE "${RT64_RASTER_OLD}" "${RT64_RASTER_NEW}" RT64_RASTER_SOURCE "${RT64_RASTER_SOURCE}")
set(RT64_RASTER_SOURCE "#include <cstdlib>\nstatic bool rt64MacDualSourceWorkaround() {\n    static const bool enabled = std::getenv(\"RT64_NO_DUAL_SOURCE_WORKAROUND\") == nullptr;\n    return enabled;\n}\n${RT64_RASTER_SOURCE}")
file(WRITE "${RT64_RASTER_PATCHED}.staging" "${RT64_RASTER_SOURCE}")
configure_file("${RT64_RASTER_PATCHED}.staging" "${RT64_RASTER_PATCHED}" COPYONLY)
get_target_property(RT64_RASTER_SOURCES_LIST rt64 SOURCES)
list(TRANSFORM RT64_RASTER_SOURCES_LIST REPLACE "^.*/render/rt64_raster_shader\\.cpp$" "${RT64_RASTER_PATCHED}")
list(FIND RT64_RASTER_SOURCES_LIST "${RT64_RASTER_PATCHED}" RT64_RASTER_PATCHED_INDEX)
if(RT64_RASTER_PATCHED_INDEX EQUAL -1)
    message(FATAL_ERROR "Could not substitute the patched rt64_raster_shader.cpp")
endif()
set_property(TARGET rt64 PROPERTY SOURCES "${RT64_RASTER_SOURCES_LIST}")
# The patched copy lives in the build tree, so its quoted includes ("rt64_raster_shader.h",
# "rt64_descriptor_sets.h", "rt64_render_target.h") no longer resolve next to the original in
# src/render. Put that folder on rt64's include path. (Blocksphere did this in a separate block of
# its CMakeLists that was not carried over at first; the build failed with "'rt64_raster_shader.h'
# file not found".)
target_include_directories(rt64 PRIVATE "${RT64_ROOT}/src/render")
