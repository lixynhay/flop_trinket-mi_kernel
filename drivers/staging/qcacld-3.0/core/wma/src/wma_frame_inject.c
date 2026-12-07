/*
 * See wma_frame_inject.h. Vdev creation lives in wlan_hdd_main.c
 * (hdd_inject_get_tx_vdev_id()); this file only builds and sends the
 * WMI mgmt-TX command.
 *
 * Adapted from ex18a/qcacld-monitor-injection (MIT), qcacld 5.2.022.12B.
 */
#include "wma.h"
#include "wma_api.h"
#include "cds_api.h"
#include "wmi_unified_api.h"
#include "qdf_nbuf.h"
#include "qdf_types.h"
#include "qdf_mem.h"
#include "wma_frame_inject.h"

QDF_STATUS wma_inject_frame_via_vdev(void *wma_context, uint8_t tx_vdev_id,
				     uint8_t *frame, uint32_t frame_len)
{
	tp_wma_handle wma_handle = (tp_wma_handle)wma_context;
	struct wmi_mgmt_params mgmt_param;
	qdf_nbuf_t wmi_buf;
	uint8_t *frame_data;
	QDF_STATUS status;

	if (!wma_handle || !frame || !frame_len) {
		WMA_LOGE("wma_inject: invalid parameters");
		return QDF_STATUS_E_INVAL;
	}
	if (tx_vdev_id >= wma_handle->max_bssid ||
	    !wma_handle->interfaces[tx_vdev_id].vdev_active) {
		WMA_LOGE("wma_inject: tx vdev %u not active", tx_vdev_id);
		return QDF_STATUS_E_INVAL;
	}

	wmi_buf = qdf_nbuf_alloc(NULL, frame_len, 0, 0, false);
	if (!wmi_buf) {
		WMA_LOGE("wma_inject: qdf_nbuf_alloc failed");
		return QDF_STATUS_E_NOMEM;
	}
	frame_data = qdf_nbuf_put_tail(wmi_buf, frame_len);
	if (!frame_data) {
		qdf_nbuf_free(wmi_buf);
		return QDF_STATUS_E_NOMEM;
	}
	qdf_mem_copy(frame_data, frame, frame_len);

	qdf_mem_zero(&mgmt_param, sizeof(mgmt_param));
	mgmt_param.tx_frame = wmi_buf;
	mgmt_param.frm_len = frame_len;
	mgmt_param.vdev_id = tx_vdev_id;
	mgmt_param.chanfreq = 0;
	mgmt_param.pdata = frame_data;
	mgmt_param.qdf_ctx = cds_get_context(QDF_MODULE_ID_QDF_DEVICE);
	mgmt_param.tx_params_valid = false;
	mgmt_param.use_6mbps = 0;

	status = wmi_mgmt_unified_cmd_send(wma_handle->wmi_handle, &mgmt_param);
	WMA_LOGD("wma_inject: sent frame len=%u via vdev=%u, status=%d",
		 frame_len, tx_vdev_id, status);
	if (QDF_IS_STATUS_ERROR(status)) {
		WMA_LOGE("wma_inject: wmi_mgmt_unified_cmd_send failed: %d",
			 status);
		qdf_nbuf_free(wmi_buf);
	}
	return status;
}
