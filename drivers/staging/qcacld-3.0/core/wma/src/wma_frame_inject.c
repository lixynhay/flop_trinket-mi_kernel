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

/*
 * Frame injection for qcacld-3.0 monitor mode.
 *
 * WHY THIS FILE EXISTS (and what the previous version got wrong)
 * --------------------------------------------------------------
 * Firmware silently drops management TX tagged with a monitor-type vdev, so
 * injected frames are tagged with the vdev id of a real hidden STA vdev
 * (created in wlan_hdd_main.c via hdd_open_adapter()/hdd_start_adapter()).
 *
 * The previous version called wmi_mgmt_unified_cmd_send() directly and never
 * set mgmt_param.desc_id, so every frame went out with desc_id 0 while no
 * descriptor was registered in the mgmt-TX descriptor pool. The firmware
 * completion then hit tgt_mgmt_txrx_tx_completion_handler(), which either
 * bailed out ("Mgmt desc empty for id 0") -- leaking the nbuf and the DMA
 * mapping -- or, worse, freed a descriptor that belonged to somebody else.
 * After a few thousand frames the pool was exhausted and injection stopped.
 *
 * The fix is to route through wlan_mgmt_txrx_mgmt_frame_tx(), the driver's
 * own path: it allocates a descriptor from mgmt_desc_pool, balances the peer
 * refcount, and the completion handler frees the nbuf for us (it does that
 * whenever no completion callback is registered -- see the tx_ota_comp_cb
 * we do register, which takes ownership of the nbuf itself).
 *
 * Because ndo_start_xmit() runs in atomic context, frames are queued here and
 * transmitted from a workqueue.
 */

#include "wma.h"
#include "wma_api.h"
#include "cds_api.h"
#include "wmi_unified_api.h"
#include "wni_api.h"
#include "ani_global.h"
#include "qdf_nbuf.h"
#include "qdf_types.h"
#include "qdf_util.h"
#include "qdf_mem.h"
#include "qdf_list.h"
#include "qdf_lock.h"
#include "qdf_defer.h"
#include "wlan_objmgr_psoc_obj.h"
#include "wlan_objmgr_pdev_obj.h"
#include "wlan_mgmt_txrx_utils_api.h"
#include "wma_frame_inject.h"

/**
 * struct wma_inject_node - one queued frame
 * @node:    list linkage (must stay first: the list node address is the
 *           node address, so no container_of() is needed)
 * @nbuf:    frame buffer, ownership moves to the driver once sent
 * @len:     frame length
 * @vdev_id: vdev to transmit as
 */
struct wma_inject_node {
	qdf_list_node_t node;
	qdf_nbuf_t nbuf;
	uint32_t len;
	uint8_t vdev_id;
};

/*
 * Initialisation state. Initialisation happens exactly once, from
 * wma_start() in process context; the enqueue path only ever reads this.
 * The claim uses atomic_cmpxchg() so a second wma_start() cannot run the
 * init twice, and no caller can observe READY before the queue, spinlock and
 * work item exist.
 */
#define WMA_INJECT_STATE_UNINIT	0
#define WMA_INJECT_STATE_INIT	1
#define WMA_INJECT_STATE_READY	2

static qdf_list_t g_inject_queue;
static qdf_spinlock_t g_inject_lock;
static qdf_work_t g_inject_work;
static qdf_atomic_t g_inject_state;
static struct wma_inject_stats g_inject_stats;

static bool wma_inject_ready(void)
{
	if (qdf_atomic_read(&g_inject_state) != WMA_INJECT_STATE_READY)
		return false;

	/*
	 * DEEP-01: pair with the qdf_wmb() in wma_inject_init(). atomic_read()
	 * is a relaxed READ_ONCE on arm64, so without this barrier another CPU
	 * could observe READY before the queue, spinlock and work item created
	 * by the writer become visible.
	 */
	qdf_rmb();

	return true;
}

static void wma_inject_worker(void *context);

/**
 * wma_inject_init() - create the queue and worker
 *
 * Called only from wma_start(), in process context. atomic_cmpxchg() makes
 * the claim single-winner: the state moves UNINIT -> INIT -> READY, and no
 * other thread can observe READY while the objects are still being built.
 *
 * Return: true if the queue is ready for use
 */
static bool wma_inject_init(void)
{
	int prev;

	prev = atomic_cmpxchg(&g_inject_state, WMA_INJECT_STATE_UNINIT,
			      WMA_INJECT_STATE_INIT);
	if (prev == WMA_INJECT_STATE_READY)
		return true;
	if (prev != WMA_INJECT_STATE_UNINIT) {
		/* Another initialisation is in flight. */
		return false;
	}

	qdf_spinlock_create(&g_inject_lock);
	qdf_list_create(&g_inject_queue, WMA_INJECT_QUEUE_DEPTH);
	qdf_create_work(0, &g_inject_work, wma_inject_worker, NULL);

	/*
	 * DEEP-01: publish the objects before the flag. atomic_set() is a
	 * relaxed WRITE_ONCE on arm64, so this barrier is what makes the
	 * "no caller can observe READY before the queue exists" guarantee
	 * actually hold.
	 */
	qdf_wmb();
	qdf_atomic_set(&g_inject_state, WMA_INJECT_STATE_READY);

	WMA_LOGI("wma_inject: queue initialised, depth %d",
		 WMA_INJECT_QUEUE_DEPTH);
	return true;
}

/**
 * wma_inject_find_peer() - resolve a peer for the frame's addresses
 * @wma_handle: WMA handle
 * @frame:      raw 802.11 frame
 * @len:        frame length
 *
 * Injected frames are sent as our hidden STA vdev, so i_addr2 is normally the
 * vdev's own MAC and matches its self-peer. We try addr1, addr2, addr3 in
 * turn, mirroring what wma_data.c does for mgmt TX.
 *
 * Returns a peer with a reference held (caller must release), or NULL.
 */
static struct wlan_objmgr_peer *wma_inject_find_peer(tp_wma_handle wma_handle,
						     uint8_t *frame,
						     uint32_t len)
{
	struct wlan_objmgr_psoc *psoc;
	struct ieee80211_frame *wh;
	struct wlan_objmgr_peer *peer;
	uint8_t pdev_id;

	if (!wma_handle || !wma_handle->psoc || !wma_handle->pdev)
		return NULL;

	if (len < sizeof(struct ieee80211_frame))
		return NULL;

	psoc = wma_handle->psoc;
	pdev_id = wlan_objmgr_pdev_get_pdev_id(wma_handle->pdev);
	wh = (struct ieee80211_frame *)frame;

	peer = wlan_objmgr_get_peer(psoc, pdev_id, wh->i_addr1,
				    WLAN_MGMT_NB_ID);
	if (!peer)
		peer = wlan_objmgr_get_peer(psoc, pdev_id, wh->i_addr2,
					    WLAN_MGMT_NB_ID);
	if (!peer)
		peer = wlan_objmgr_get_peer(psoc, pdev_id, wh->i_addr3,
					    WLAN_MGMT_NB_ID);

	return peer;
}

/**
 * wma_inject_ota_comp_cb() - firmware TX completion for an injected frame
 * @context:           unused
 * @buf:               the nbuf we handed over
 * @status:            firmware status
 * @tx_compl_params:   unused
 *
 * Registering this callback transfers nbuf ownership to us: the driver only
 * frees the buffer itself when no callback is registered.
 */
static QDF_STATUS wma_inject_ota_comp_cb(void *context, qdf_nbuf_t buf,
					 uint32_t status, void *tx_compl_params)
{
	qdf_spin_lock_bh(&g_inject_lock);
	if (status == 0)
		g_inject_stats.fw_compl_ok++;
	else
		g_inject_stats.fw_compl_err++;
	qdf_spin_unlock_bh(&g_inject_lock);

	if (status != 0)
		WMA_LOGD("wma_inject: fw completion status %u", status);

	qdf_nbuf_free(buf);

	return QDF_STATUS_SUCCESS;
}

/**
 * wma_inject_send_one() - transmit one queued frame (process context)
 * @entry: node to send; always consumed (nbuf freed, node freed)
 */
static void wma_inject_send_one(struct wma_inject_node *entry)
{
	tp_wma_handle wma_handle = cds_get_context(QDF_MODULE_ID_WMA);
	struct wlan_objmgr_psoc *psoc = NULL;
	struct wlan_objmgr_pdev *pdev = NULL;
	struct wmi_mgmt_params mgmt_param;
	struct wlan_objmgr_peer *peer;
	QDF_STATUS status;
	int attempt;
	bool handed_over = false;
	bool psoc_ref = false;
	bool pdev_ref = false;

	if (!wma_handle) {
		qdf_spin_lock_bh(&g_inject_lock);
		g_inject_stats.dropped_invalid++;
		qdf_spin_unlock_bh(&g_inject_lock);
		goto free_nbuf;
	}

	/*
	 * SEC-07: hold objmgr references on psoc/pdev for the duration of the
	 * send. Without them a concurrent SSR (or module teardown) can destroy
	 * these objects while the worker still dereferences them.
	 * try_get_ref() rather than get_ref(): during shutdown the object may
	 * already be going away and get_ref() would assert.
	 */
	psoc = wma_handle->psoc;
	if (!psoc ||
	    QDF_IS_STATUS_ERROR(wlan_objmgr_psoc_try_get_ref(psoc,
							WLAN_LEGACY_WMA_ID))) {
		qdf_spin_lock_bh(&g_inject_lock);
		g_inject_stats.dropped_no_vdev++;
		qdf_spin_unlock_bh(&g_inject_lock);
		goto free_nbuf;
	}
	psoc_ref = true;

	pdev = wma_handle->pdev;
	if (!pdev ||
	    QDF_IS_STATUS_ERROR(wlan_objmgr_pdev_try_get_ref(pdev,
							WLAN_LEGACY_WMA_ID))) {
		qdf_spin_lock_bh(&g_inject_lock);
		g_inject_stats.dropped_no_vdev++;
		qdf_spin_unlock_bh(&g_inject_lock);
		goto free_nbuf;
	}
	pdev_ref = true;

	if (entry->vdev_id >= wma_handle->max_bssid ||
	    !wma_handle->interfaces[entry->vdev_id].vdev_active) {
		qdf_spin_lock_bh(&g_inject_lock);
		g_inject_stats.dropped_no_vdev++;
		qdf_spin_unlock_bh(&g_inject_lock);
		goto free_nbuf;
	}

	qdf_mem_zero(&mgmt_param, sizeof(mgmt_param));
	mgmt_param.tx_frame = entry->nbuf;
	mgmt_param.frm_len = entry->len;
	mgmt_param.vdev_id = entry->vdev_id;
	mgmt_param.chanfreq = 0;
	mgmt_param.pdata = qdf_nbuf_data(entry->nbuf);
	mgmt_param.qdf_ctx = cds_get_context(QDF_MODULE_ID_QDF_DEVICE);
	mgmt_param.tx_params_valid = false;
	mgmt_param.use_6mbps = 0;

	for (attempt = 0; attempt <= WMA_INJECT_MAX_RETRY; attempt++) {
		peer = wma_inject_find_peer(wma_handle,
					    qdf_nbuf_data(entry->nbuf),
					    entry->len);
		if (!peer) {
			qdf_spin_lock_bh(&g_inject_lock);
			g_inject_stats.dropped_no_peer++;
			qdf_spin_unlock_bh(&g_inject_lock);
			goto free_nbuf;
		}

		/*
		 * desc_id is allocated from mgmt_desc_pool inside this call and
		 * the completion handler returns it to the pool. Never pass a
		 * vdev id / session id here -- that is what leaked the pool.
		 */
		status = wlan_mgmt_txrx_mgmt_frame_tx(peer,
						      wma_handle->mac_context,
						      entry->nbuf, NULL,
						      wma_inject_ota_comp_cb,
						      WLAN_UMAC_COMP_MLME,
						      &mgmt_param);

		wlan_objmgr_peer_release_ref(peer, WLAN_MGMT_NB_ID);

		if (!QDF_IS_STATUS_ERROR(status)) {
			handed_over = true;
			break;
		}

		/* nbuf is still ours on the error path; safe to retry */
		qdf_spin_lock_bh(&g_inject_lock);
		g_inject_stats.retries++;
		qdf_spin_unlock_bh(&g_inject_lock);

		WMA_LOGD("wma_inject: send attempt %d failed, status %d",
			 attempt, status);
	}

	qdf_spin_lock_bh(&g_inject_lock);
	if (handed_over)
		g_inject_stats.sent_ok++;
	else
		g_inject_stats.dropped_send_fail++;
	qdf_spin_unlock_bh(&g_inject_lock);

free_nbuf:
	/* SEC-07: drop the objmgr references on every exit path. */
	if (pdev_ref)
		wlan_objmgr_pdev_release_ref(pdev, WLAN_LEGACY_WMA_ID);
	if (psoc_ref)
		wlan_objmgr_psoc_release_ref(psoc, WLAN_LEGACY_WMA_ID);

	/* Only free when ownership did not move to the driver. */
	if (!handed_over)
		qdf_nbuf_free(entry->nbuf);

	qdf_mem_free(entry);
}

/**
 * wma_inject_worker() - drain the injection queue
 * @context: unused
 */
static void wma_inject_worker(void *context)
{
	qdf_list_node_t *node;

	for (;;) {
		node = NULL;

		qdf_spin_lock_bh(&g_inject_lock);
		if (qdf_list_remove_front(&g_inject_queue, &node) !=
		    QDF_STATUS_SUCCESS) {
			qdf_spin_unlock_bh(&g_inject_lock);
			break;
		}
		if (g_inject_stats.queued_now)
			g_inject_stats.queued_now--;
		qdf_spin_unlock_bh(&g_inject_lock);

		if (!node)
			break;

		/* node is the first member, so this cast is exact */
		wma_inject_send_one((struct wma_inject_node *)node);
	}
}

QDF_STATUS wma_inject_frame_via_vdev(void *wma_context, uint8_t tx_vdev_id,
				     uint8_t *frame, uint32_t frame_len)
{
	tp_wma_handle wma_handle = (tp_wma_handle)wma_context;
	struct wma_inject_node *entry;
	uint8_t *dst;
	uint32_t depth;

	if (!wma_handle || !frame || !frame_len) {
		WMA_LOGE("wma_inject: invalid parameters");
		return QDF_STATUS_E_INVAL;
	}

	/*
	 * DEEP-01: the queue is initialised once, from wma_start(). The
	 * enqueue path never initialises and never takes g_inject_lock while
	 * the state is not READY -- doing so would touch an uninitialised
	 * spinlock.
	 */
	if (!wma_inject_ready())
		return QDF_STATUS_E_AGAIN;

	/* Backpressure: refuse new frames when the queue is saturated. */
	qdf_spin_lock_bh(&g_inject_lock);
	depth = g_inject_stats.queued_now;
	if (depth >= WMA_INJECT_QUEUE_DEPTH) {
		g_inject_stats.dropped_full++;
		qdf_spin_unlock_bh(&g_inject_lock);
		WMA_LOGD("wma_inject: queue full (%u), dropping frame", depth);
		return QDF_STATUS_E_RESOURCES;
	}
	qdf_spin_unlock_bh(&g_inject_lock);

	entry = qdf_mem_malloc(sizeof(*entry));
	if (!entry) {
		qdf_spin_lock_bh(&g_inject_lock);
		g_inject_stats.dropped_invalid++;
		qdf_spin_unlock_bh(&g_inject_lock);
		return QDF_STATUS_E_NOMEM;
	}

	/*
	 * qdf_nbuf_alloc() picks GFP_ATOMIC automatically when called from
	 * atomic context (see __qdf_nbuf_alloc), so this is safe here.
	 */
	entry->nbuf = qdf_nbuf_alloc(NULL, frame_len, 0, 0, false);
	if (!entry->nbuf) {
		qdf_mem_free(entry);
		qdf_spin_lock_bh(&g_inject_lock);
		g_inject_stats.dropped_invalid++;
		qdf_spin_unlock_bh(&g_inject_lock);
		return QDF_STATUS_E_NOMEM;
	}

	dst = qdf_nbuf_put_tail(entry->nbuf, frame_len);
	if (!dst) {
		/*
		 * SEC-08: __qdf_nbuf_put_tail() already calls
		 * dev_kfree_skb_any() when pskb_expand_head() fails, then
		 * returns NULL. Freeing it again here would be a double free.
		 */
		entry->nbuf = NULL;
		qdf_mem_free(entry);
		qdf_spin_lock_bh(&g_inject_lock);
		g_inject_stats.dropped_invalid++;
		qdf_spin_unlock_bh(&g_inject_lock);
		return QDF_STATUS_E_NOMEM;
	}

	qdf_mem_copy(dst, frame, frame_len);
	entry->len = frame_len;
	entry->vdev_id = tx_vdev_id;

	qdf_spin_lock_bh(&g_inject_lock);
	if (qdf_list_insert_back(&g_inject_queue, &entry->node) !=
	    QDF_STATUS_SUCCESS) {
		g_inject_stats.dropped_full++;
		qdf_spin_unlock_bh(&g_inject_lock);
		qdf_nbuf_free(entry->nbuf);
		qdf_mem_free(entry);
		return QDF_STATUS_E_RESOURCES;
	}

	g_inject_stats.queued++;
	g_inject_stats.queued_now++;
	if (g_inject_stats.queued_now > g_inject_stats.high_watermark)
		g_inject_stats.high_watermark = g_inject_stats.queued_now;
	qdf_spin_unlock_bh(&g_inject_lock);

	qdf_sched_work(0, &g_inject_work);

	return QDF_STATUS_SUCCESS;
}

void wma_inject_get_stats(struct wma_inject_stats *out)
{
	if (!out)
		return;

	/*
	 * SEC-02: g_inject_lock is only valid after wma_inject_init().
	 * Taking it before that is undefined behaviour.
	 */
	if (!wma_inject_ready()) {
		qdf_mem_zero(out, sizeof(*out));
		return;
	}

	qdf_spin_lock_bh(&g_inject_lock);
	*out = g_inject_stats;
	qdf_spin_unlock_bh(&g_inject_lock);
}

void wma_inject_reset_stats(void)
{
	if (!wma_inject_ready())
		return;

	qdf_spin_lock_bh(&g_inject_lock);
	qdf_mem_zero(&g_inject_stats, sizeof(g_inject_stats));
	qdf_spin_unlock_bh(&g_inject_lock);
}

/**
 * wma_inject_deinit() - cancel the worker and free the queue
 *
 * SEC-01: without this, a work item queued on system_wq can run after the
 * module text has been freed (rmmod wlan with frames still queued), which is
 * a use-after-free leading to a kernel panic.
 */
void wma_inject_start(void)
{
	(void)wma_inject_init();
}

void wma_inject_deinit(void)
{
	if (!wma_inject_ready())
		return;

	/* Prevent re-scheduling, then wait for a possibly running worker. */
	qdf_cancel_work(&g_inject_work);
	qdf_flush_work(&g_inject_work);

	/* Now nothing can touch the queue; drop whatever is left. */
	wma_inject_flush();

	qdf_destroy_work(0, &g_inject_work);
	qdf_spinlock_destroy(&g_inject_lock);

	qdf_atomic_set(&g_inject_state, WMA_INJECT_STATE_UNINIT);

	WMA_LOGI("wma_inject: queue torn down");
}

void wma_inject_flush(void)
{
	qdf_list_node_t *node;
	struct wma_inject_node *entry;

	if (!wma_inject_ready())
		return;

	for (;;) {
		node = NULL;

		qdf_spin_lock_bh(&g_inject_lock);
		if (qdf_list_remove_front(&g_inject_queue, &node) !=
		    QDF_STATUS_SUCCESS) {
			g_inject_stats.queued_now = 0;
			qdf_spin_unlock_bh(&g_inject_lock);
			break;
		}
		if (g_inject_stats.queued_now)
			g_inject_stats.queued_now--;
		qdf_spin_unlock_bh(&g_inject_lock);

		if (!node)
			break;

		entry = (struct wma_inject_node *)node;
		qdf_nbuf_free(entry->nbuf);
		qdf_mem_free(entry);
	}
}
