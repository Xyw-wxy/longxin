#ifndef VISION_CNN_API_H
#define VISION_CNN_API_H

#include <stdint.h>

/*
 * Vision CNN for the AV security sentinel.
 *
 * Default build (USE_LACC_CNN=1): HAS_LACC CNNAccelerator via AccelConvFuncs
 * (same closed-loop path as examples/lenet_lacc_sim).
 *
 * Fallbacks: CLOUD_FAST_CNN tiny soft pool+FC, or full soft ConvFuncs LeNet.
 *
 * Frame source: curated 28x28 patches or live int8 image from camera overlay.
 */

#define VISION_IMG_H 28
#define VISION_IMG_W 28
#define VISION_CNN_CLASSES 10

/* Digits treated as visual "fault / status jump" codes on the panel. */
#define VISION_ALARM_MASK ((1u << 1) | (1u << 4) | (1u << 7))

struct vision_cnn_result {
	unsigned int class_id;
	int score;          /* max logit (top-1) */
	int margin;         /* top-1 minus top-2 logit; low => unreliable */
	unsigned int alarm; /* 1 if class in VISION_ALARM_MASK */
	unsigned int ok;    /* 1 if inference finished and accepted */
};

/* Run one inference on test_image[idx % N]. Returns 0 on success. */
int vision_cnn_infer(unsigned int idx, struct vision_cnn_result *out);

/* Run inference on a caller-provided 28x28 signed image. */
int vision_cnn_infer_image(const int8_t *image, struct vision_cnn_result *out);

/*
 * AV-joint image pick: when audio_hi, prefer curated patches whose
 * ground-truth digit is in VISION_ALARM_MASK (fault codes 1/4/7).
 * Otherwise rotate normal patches. Stand-in until cam→CPU FB exists.
 */
unsigned int vision_cnn_pick_idx(unsigned int seq, unsigned int audio_hi);

unsigned int vision_cnn_num_images(void);

#endif
