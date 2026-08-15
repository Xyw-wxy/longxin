#ifndef SENTINEL_UI_H
#define SENTINEL_UI_H

void sentinel_ui_idle(void);
void sentinel_ui_alarm(void);
void sentinel_ui_audio_bars(unsigned int level);
void sentinel_ui_class(unsigned int cls, unsigned int alarm);
void sentinel_ui_show(unsigned int audio_level, unsigned int cls,
		      unsigned int alarm);

#endif
