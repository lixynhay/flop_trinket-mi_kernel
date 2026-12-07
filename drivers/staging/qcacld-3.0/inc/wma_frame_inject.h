/*
 * Copyright (c) 2026 ex18a <https://github.com/ex18a/qcacld-monitor-injection>
 * Copyright (c) 2026 FlopKernel contributors
 *
 * Portions derived from ex18a/qcacld-monitor-injection, distributed under
 * the MIT License:
 *
 *   Permission is hereby granted, free of charge, to any person obtaining a
 *   copy of this software and associated documentation files (the "Software"),
 *   to deal in the Software without restriction, including without limitation
 *   the rights to use, copy, modify, merge, publish, distribute, sublicense,
 *   and/or sell copies of the Software, and to permit persons to whom the
 *   Software is furnished to do so, subject to the following conditions:
 *
 *   The above copyright notice and this permission notice shall be included in
 *   all copies or substantial portions of the Software.
 *
 *   THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 *   IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 *   FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL
 *   THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 *   LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 *   FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
 *   DEALINGS IN THE SOFTWARE.
 */

#ifndef __WMA_FRAME_INJECT_H
#define __WMA_FRAME_INJECT_H

#include <qdf_types.h>
#include <qdf_status.h>
#include <qdf_nbuf.h>

/* Bounded queue: enqueue happens in atomic (ndo_start_xmit) context, the
 * actual TX runs from a workqueue. Frames beyond this depth are dropped
 * (backpressure) rather than growing the queue without limit.
 */
#define WMA_INJECT_QUEUE_DEPTH	64

/* Synchronous re-send attempts before a frame is dropped. */
#define WMA_INJECT_MAX_RETRY	2

/**
 * struct wma_inject_stats - frame injection counters
 * @queued:          frames accepted into the queue
 * @sent_ok:         frames handed to the mgmt-TX path successfully
 * @dropped_full:    dropped because the queue was full (backpressure)
 * @dropped_invalid: dropped because of bad arguments / short frame
 * @dropped_no_vdev: dropped because the target vdev is not active
 * @dropped_no_peer: dropped because no peer matched the frame addresses
 * @dropped_send_fail: dropped after exhausting retries
 * @retries:         synchronous re-send attempts performed
 * @fw_compl_ok:     firmware TX completions with success status
 * @fw_compl_err:    firmware TX completions with error status
 * @queued_now:      current queue depth
 * @high_watermark:  maximum observed queue depth
 */
struct wma_inject_stats {
	uint64_t queued;
	uint64_t sent_ok;
	uint64_t dropped_full;
	uint64_t dropped_invalid;
	uint64_t dropped_no_vdev;
	uint64_t dropped_no_peer;
	uint64_t dropped_send_fail;
	uint64_t retries;
	uint64_t fw_compl_ok;
	uint64_t fw_compl_err;
	uint32_t queued_now;
	uint32_t high_watermark;
};

/**
 * wma_inject_frame_via_vdev() - queue a raw 802.11 frame for injection
 * @wma_context: WMA handle (from cds_get_context(QDF_MODULE_ID_WMA))
 * @tx_vdev_id:  vdev to transmit the frame as (hidden STA vdev)
 * @frame:       raw 802.11 frame, no radiotap
 * @frame_len:   frame length in bytes
 *
 * Safe to call from atomic context (ndo_start_xmit): the frame is copied
 * and queued, and a work item is scheduled to do the actual TX.
 *
 * Return: QDF_STATUS_SUCCESS if the frame was queued
 */
QDF_STATUS wma_inject_frame_via_vdev(void *wma_context, uint8_t tx_vdev_id,
				     uint8_t *frame, uint32_t frame_len);

/**
 * wma_inject_get_stats() - copy current counters
 * @out: destination
 */
void wma_inject_get_stats(struct wma_inject_stats *out);

/**
 * wma_inject_reset_stats() - zero the counters
 */
void wma_inject_reset_stats(void);

/**
 * wma_inject_flush() - drop every queued frame
 *
 * Frames already handed to the firmware are not affected.
 */
void wma_inject_flush(void);

/**
 * wma_inject_start() - create the queue and worker (process context)
 *
 * Call from wma_start(). Idempotent.
 */
void wma_inject_start(void);

/**
 * wma_inject_deinit() - tear down the queue and its worker
 *
 * Must be called before the module is unloaded, otherwise a work item can be
 * dispatched into freed module text. Safe to call when never initialised.
 */
void wma_inject_deinit(void);

#endif /* __WMA_FRAME_INJECT_H */
