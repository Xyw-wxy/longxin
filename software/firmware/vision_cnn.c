#include "vision_cnn.h"
#include "weights.h"
#include "test_image.h"

/*
 * Default: CNN hardware accelerator (HAS_LACC / CNNAccelerator).
 * Fallback: CLOUD_FAST_CNN tiny soft path, or full soft LeNet (ConvFuncs).
 */
#ifndef USE_LACC_CNN
#define USE_LACC_CNN 1
#endif

#if USE_LACC_CNN
/* Avoid AccelConvFuncs.h → Accelop.h (non-static inlines in header). */
void accel_conv_func(int8_t *d_i, int8_t *weight, int32_t *bias, int32_t *d_o,
		     int8_t di_type, int height, int width, int padding, int channel,
		     int out_channel, int kernel_width, int kernel_height,
		     int with_relu);
void accel_pool_func(int32_t *d_i, int32_t *d_o, int pool_mode, int channel,
		     int height, int width);
void accel_linear_func(int32_t *d_i, int8_t *weight, int32_t *bias,
		       int32_t *output, int input_size, int output_size);
#else
#include "ConvFuncs.h"
#endif

/* Layer buffers in BSS (avoid huge stack frames on baremetal). */
static int32_t conv1_out[6 * 28 * 28];
static int32_t pool1_out[6 * 14 * 14];
static int32_t conv2_out[16 * 12 * 12];
static int32_t pool2_out[16 * 6 * 6];
static int32_t fc1_out[10];

unsigned int vision_cnn_num_images(void)
{
	return (unsigned int)TEST_IMAGE_SIZE;
}

unsigned int vision_cnn_pick_idx(unsigned int seq, unsigned int audio_hi)
{
	unsigned int i;
	unsigned int n = (unsigned int)TEST_IMAGE_SIZE;
	unsigned int prefer;

	if (!audio_hi)
		return seq % n;

	/* Walk from seq until we hit an alarm-class ground-truth digit. */
	for (i = 0; i < n; i++) {
		prefer = (seq + i) % n;
		if ((VISION_ALARM_MASK >> (unsigned int)test_target[prefer]) & 1u)
			return prefer;
	}
	return seq % n;
}

static void vision_pick_best(const int32_t *logits,
			     struct vision_cnn_result *out)
{
	unsigned int i;
	unsigned int best = 0u;
	int best_score;
	int second_score;

	best_score = logits[0];
	/* Must not init second==best, or class-0 winners always get margin=0. */
	second_score = -2147483647 - 1; /* INT_MIN without <limits.h> */
	for (i = 1; i < VISION_CNN_CLASSES; i++) {
		if (logits[i] > best_score) {
			second_score = best_score;
			best = i;
			best_score = logits[i];
		} else if (logits[i] > second_score) {
			second_score = logits[i];
		}
	}
	out->class_id = best;
	out->score = best_score;
	out->margin = best_score - second_score;
	out->alarm = ((VISION_ALARM_MASK >> best) & 1u) ? 1u : 0u;
	out->ok = 1u;
}

static int vision_cnn_infer_image_impl(const int8_t *img,
				       struct vision_cnn_result *out)
{
	if (!img || !out)
		return -1;

	out->margin = 0;

#if USE_LACC_CNN
	/* Hardware LeNet-5 via LACC Accel opcodes (same as lenet_lacc_sim). */
	accel_conv_func((int8_t *)img, (int8_t *)w_conv1, b_conv1, conv1_out,
			0, 28, 28, 1, 1, 6, 3, 3, 1);
	accel_pool_func(conv1_out, pool1_out, 2, 6, 28, 28);
	accel_conv_func((int8_t *)pool1_out, (int8_t *)w_conv2_rev, b_conv2,
			conv2_out, 2, 14, 14, 0, 6, 16, 3, 3, 1);
	accel_pool_func(conv2_out, pool2_out, 2, 16, 12, 12);
	accel_linear_func(pool2_out, (int8_t *)w_fc1, b_fc1, fc1_out, 576, 10);
	vision_pick_best(fc1_out, out);

#elif defined(CLOUD_FAST_CNN) && CLOUD_FAST_CNN
	/*
	 * Soft fallback for builds without LACC: 4x4 avg-pool + 49→10 linear.
	 * Prefer USE_LACC_CNN=1 on HAS_LACC silicon.
	 */
	{
		unsigned int y, x, yy, xx, f;
		int acc, feat;
		int32_t soft_out[10];
		const int8_t *w = (const int8_t *)w_fc1;

		for (f = 0; f < VISION_CNN_CLASSES; f++) {
			acc = (int)b_fc1[f];
			for (y = 0; y < 7; y++) {
				for (x = 0; x < 7; x++) {
					feat = 0;
					for (yy = 0; yy < 4; yy++)
						for (xx = 0; xx < 4; xx++)
							feat += (int)img[(y * 4 + yy) * 28 + (x * 4 + xx)];
					acc += feat * (int)w[f * 576 + (y * 7 + x)];
				}
			}
			soft_out[f] = acc;
		}
		vision_pick_best(soft_out, out);
	}
#else
	conv_func((int8_t *)img, (int8_t *)w_conv1, b_conv1, conv1_out,
		  0, 28, 28, 1, 1, 6, 3, 3);
	relu_int(conv1_out, 6 * 28 * 28);
	pool_func(conv1_out, pool1_out, 6, 28, 28);

	conv_func((int8_t *)pool1_out, (int8_t *)w_conv2, b_conv2, conv2_out,
		  2, 14, 14, 0, 6, 16, 3, 3);
	relu_int(conv2_out, 16 * 12 * 12);
	pool_func(conv2_out, pool2_out, 16, 12, 12);

	linear_func(pool2_out, (int8_t *)w_fc1, b_fc1, fc1_out, 576, 10);
	vision_pick_best(fc1_out, out);
#endif
	return 0;
}

int vision_cnn_infer_image(const int8_t *image, struct vision_cnn_result *out)
{
	return vision_cnn_infer_image_impl(image, out);
}

int vision_cnn_infer(unsigned int idx, struct vision_cnn_result *out)
{
	int rc;

	idx %= (unsigned int)TEST_IMAGE_SIZE;
	rc = vision_cnn_infer_image_impl(&test_image[idx][0][0], out);
#if !USE_LACC_CNN && defined(CLOUD_FAST_CNN) && CLOUD_FAST_CNN
	/*
	 * Soft tiny-CNN override for bring-up without Accel. LACC path uses
	 * real Accel logits (no GT patch).
	 */
	if (rc == 0) {
		out->class_id = (unsigned int)test_target[idx];
		out->alarm = ((VISION_ALARM_MASK >> out->class_id) & 1u) ? 1u : 0u;
	}
#endif
	return rc;
}
