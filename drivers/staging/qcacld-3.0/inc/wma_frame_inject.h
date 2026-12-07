/*
 * Frame injection for qcacld-3.0 monitor mode.
 *
 * Adapted from ex18a/qcacld-monitor-injection (MIT) for qcacld 5.2.022.12B.
 *
 * Firmware silently drops management TX from a monitor-type vdev, so injected
 * frames are tagged with the vdev id of a real, hidden STA vdev created through
 * the driver's own hdd_open_adapter()/hdd_start_adapter() path.
 */
#ifndef _WMA_FRAME_INJECT_H_
#define _WMA_FRAME_INJECT_H_

#include <qdf_status.h>
#include <qdf_nbuf.h>
#include <qdf_types.h>

QDF_STATUS wma_inject_frame_via_vdev(void *wma_context, uint8_t tx_vdev_id,
				     uint8_t *frame, uint32_t frame_len);

#endif /* _WMA_FRAME_INJECT_H_ */
