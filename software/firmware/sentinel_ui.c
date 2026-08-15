/*
 * Sentinel HMI: geometric blocks on SoC DVI/VGA controller (Rect/SQU).
 * Visible once video_* is pinned to board VGA (LCD needs separate path).
 * Also drives 7-seg + dual-color LED when those MMIO paths exist.
 *
 * SIMU=1 / SIM_SENSORS builds skip MMIO so xsim does not hang on APB.
 */
#include "sentinel_ui.h"
#include "dvi.h"
#include "seg7.h"
#include "common_func.h"

#ifndef SIMU
#define SIMU 0
#endif
#ifndef SIM_SENSORS
#define SIM_SENSORS 0
#endif
#ifndef BOARD_UI
/* Board/lab bit: make BOARD_UI=1 (or SIMU=0) to drive DVI+7seg+LED. */
#define BOARD_UI (!SIMU)
#endif

#define CONFREG_LED_VA 0xbf20f300u
#define LED_ALARM_BIT  0x1u
#define LED_HB_BIT     0x2u

#define UI_AUDIO_X   40u
#define UI_AUDIO_Y   80u
#define UI_STATUS_X  220u
#define UI_STATUS_Y  120u
#define UI_CLASS_X   520u
#define UI_CLASS_Y   100u

#if BOARD_UI
#define UI_HW 1
#else
#define UI_HW 0
#endif

void sentinel_ui_idle(void)
{
#if UI_HW
	DVI_Draw_Rect(UI_STATUS_X, UI_STATUS_Y, 200u, 120u);
	DVI_Draw_SQU(UI_STATUS_X + 80u, UI_STATUS_Y + 40u, 30u);
#endif
}

void sentinel_ui_alarm(void)
{
#if UI_HW
	DVI_Draw_Rect(UI_STATUS_X, UI_STATUS_Y + 140u, 240u, 160u);
	DVI_Draw_SQU(UI_STATUS_X + 90u, UI_STATUS_Y + 180u, 50u);
#endif
}

void sentinel_ui_audio_bars(unsigned int level)
{
#if UI_HW
	unsigned int bars;
	unsigned int i;

	bars = level / 2000u;
	if (bars == 0u)
		bars = 1u;
	if (bars > 8u)
		bars = 8u;
	for (i = 0; i < bars; i++)
		DVI_Draw_Rect(UI_AUDIO_X, UI_AUDIO_Y + (7u - i) * 36u, 80u, 28u);
#else
	(void)level;
#endif
}

void sentinel_ui_class(unsigned int cls, unsigned int alarm)
{
	cls %= 10u;
#if UI_HW
	{
		unsigned int i, x, y;
		for (i = 0; i < 10u; i++) {
			x = UI_CLASS_X + (i % 5u) * 44u;
			y = UI_CLASS_Y + (i / 5u) * 44u;
			if (i == cls)
				DVI_Draw_SQU(x, y, 18u);
			else
				DVI_Draw_Rect(x, y, 28u, 28u);
		}
		setSegNum(0u, cls, 1u, alarm ? 1u : 0u);
		{
			unsigned int led = RegRead(CONFREG_LED_VA);
			if (alarm)
				led |= LED_ALARM_BIT;
			else
				led &= ~LED_ALARM_BIT;
			led ^= LED_HB_BIT;
			RegWrite(CONFREG_LED_VA, led);
		}
	}
#else
	(void)cls;
	(void)alarm;
#endif
}

void sentinel_ui_show(unsigned int audio_level, unsigned int cls,
		      unsigned int alarm)
{
	sentinel_ui_idle();
	sentinel_ui_audio_bars(audio_level);
	sentinel_ui_class(cls, alarm);
	if (alarm)
		sentinel_ui_alarm();
}
