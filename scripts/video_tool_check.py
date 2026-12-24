"""Measures the videos made by tool/video_tool_trial.dart with ffprobe/ffmpeg."""
import json
import os
import re
import subprocess
import sys

out = os.path.join(sys.argv[1], 'out')
problems = 0
# The sources made with "light" are smaller; an export never enlarges them.
light = sys.argv[2:] == ['light']
# The same names as given to the trial; empty for all.
only = os.environ.get('ONLY', '')
normal = (540, 960) if light else (720, 1280)


def probe(name):
    text = subprocess.check_output(
        ['ffprobe', '-v', 'error', '-show_format', '-show_streams', '-of', 'json',
         f'{out}/{name}.mp4'])
    return json.loads(text)


def area(name, second):
    """Colours, 40x20 points, where the label is placed."""
    return subprocess.check_output(
        ['ffmpeg', '-v', 'error', '-ss', str(second), '-i', f'{out}/{name}.mp4',
         '-frames:v', '1', '-vf', 'crop=iw/2:iw/4:iw/4:ih/4,scale=40:20',
         '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'])


def picture(name, changes):
    """Colours, 40x40 points, of the whole picture after [changes]."""
    return subprocess.check_output(
        ['ffmpeg', '-v', 'error', '-ss', '1', '-i', f'{out}/{name}.mp4',
         '-frames:v', '1', '-vf', f'{changes},scale=40:40:flags=area',
         '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'])


def change(second):
    """How much the label changes the picture there, 0 to 255. The same video
    without the label is the comparison, as its own colours vary."""
    pairs = list(zip(area('layer', second), area('compress720', second)))
    return round(sum(abs(a - b) for a, b in pairs) / len(pairs), 1)


def loudness(name, hertz, start, length):
    """Volume of one tone: 440 is the video's own sound, 1500 the voice."""
    text = subprocess.run(
        ['ffmpeg', '-hide_banner', '-ss', str(start), '-t', str(length), '-i',
         f'{out}/{name}.mp4', '-vn', '-af',
         f'bandpass=f={hertz}:width_type=h:w=60,bandpass=f={hertz}:width_type=h:w=60,volumedetect',
         '-f', 'null', '-'], capture_output=True, text=True).stderr
    return float(re.search(r'mean_volume: (-?[\d.]+|-inf) dB', text)[1])


def expect(name, what, ok, value):
    global problems
    problems += not ok
    print(f"CHECK {'ok  ' if ok else 'FAIL'} {name}: {what} = {value}")


def check(name, size, seconds, limit, sound=True):
    if only and name not in only.split(','):
        return False
    try:
        data = probe(name)
    except subprocess.CalledProcessError:
        expect(name, 'file', False, 'missing or unreadable')
        return False
    video = next(s for s in data['streams'] if s['codec_type'] == 'video')
    audio = [s for s in data['streams'] if s['codec_type'] == 'audio']
    turn = next((abs(int(s['rotation'])) for s in video.get('side_data_list', [])
                 if 'rotation' in s), 0)
    shown = (video['width'], video['height'])
    if turn % 180:
        shown = shown[::-1]
    expect(name, 'size', shown == size, shown)
    expect(name, 'codec', video['codec_name'] == 'h264', video['codec_name'])
    top, bottom = map(int, video['avg_frame_rate'].split('/'))
    expect(name, 'frames per second', top / bottom <= 30.5, round(top / bottom, 2))
    length = float(data['format']['duration'])
    expect(name, 'seconds', abs(length - seconds) <= 0.35, round(length, 2))
    rate = int(data['format']['bit_rate']) / 1e6
    # The encoder evens its rate out over time, which a short video ends before.
    expect(name, 'Mb/s', rate <= limit * (1.4 if seconds < 5 else 1.25), round(rate, 2))
    expect(name, 'sound', bool(audio) == sound,
           audio[0]['codec_name'] if audio else 'none')
    if audio and sound:
        expect(name, 'sound codec', audio[0]['codec_name'] == 'aac',
               audio[0]['codec_name'])
    tags = {**data['format'].get('tags', {}), **video.get('tags', {})}
    place = [key for key in tags if 'location' in key.lower()]
    expect(name, 'location removed', not place, place or 'yes')
    return True


plain = check('compress720', normal, 12, 4)
check('compress1080', (1080, 1920), 4 if light else 12, 8)
check('trim', normal, 5, 4)
check('speed', normal, 6, 4)
check('join', normal, 7, 4)
check('mute', normal, 12, 4, sound=False)
# Both comparisons need the plain video; without it the run already failed.
if check('layer', normal, 12, 4) and plain:
    times = {second: change(second) for second in (1, 1.8, 2.2, 3.5, 4.8, 5.2, 7)}
    expect('layer', 'label shows only from 2 s to 5 s',
           all((value > 40) if 2 < second < 5 else (value < 10)
               for second, value in times.items()), times)
    middle = area('layer', 3.5)[(10 * 40 + 20) * 3:][:3]
    expect('layer', 'label keeps its colour',
           middle[0] > 200 and middle[1] < 60 and middle[2] > 200, tuple(middle))
# Cropped to 0.6 x 0.5, turned right, mirrored and with its colours swapped.
wide = (round(normal[1] * 0.5), round(normal[0] * 0.6))
if light:
    shaped = wide
else:
    # The part is 960x648 in the phone's video, so nothing makes it smaller.
    shaped = (960, 648)
if check('shape', shaped, 2, 4) and plain:
    turns = {}
    for turn in ('null', 'transpose=1', 'transpose=2', 'hflip,vflip'):
        for flip in ('null', 'hflip'):
            turns[f'{turn},{flip}'] = picture(
                'compress720', f'crop=iw*0.6:ih*0.5:iw*0.1:ih*0.3,{turn},{flip}')
    made = picture('shape', 'null')
    # Without the label's quarter.
    rest = [i for i in range(40 * 40) if i % 40 >= 12 or i // 40 >= 12]
    far = {turn: round(sum(abs(made[i * 3 + (k + 1) % 3] - look[i * 3 + k])
                           for i in rest for k in range(3)) / len(rest) / 3, 1)
           for turn, look in turns.items()}
    best = min(far, key=far.get)
    expect('shape', 'the chosen part, turned, mirrored and coloured',
           best == 'transpose=1,hflip' and far[best] < 20, far)
    label = made[(5 * 40 + 5) * 3:][:3]
    expect('shape', 'label on top, in its own colour',
           label[0] > 200 and label[1] < 60 and label[2] > 200, tuple(label))
if check('parts', normal, 6, 4) and plain:
    def frame(name, second):
        """Colours, 40x40 points."""
        return subprocess.check_output(
            ['ffmpeg', '-v', 'error', '-ss', str(second), '-i', f'{out}/{name}.mp4',
             '-frames:v', '1', '-vf', 'scale=40:40:flags=area',
             '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'])

    def at(data, x, y):
        return tuple(data[(y * 40 + x) * 3:][:3])

    # The label covers the first quarter of the width and height.
    rest = [(x, y) for x in range(12, 40) for y in range(12, 40)]
    # The last part plays seconds 8 to 12 twice as fast.
    for shown, original in ((1, 1), (5, 10)):
        mine, theirs = frame('parts', shown), frame('compress720', original)
        far = sum(abs(a - b) for p in rest for a, b in zip(at(mine, *p), at(theirs, *p)))
        far = round(far / len(rest) / 3, 1)
        expect('parts', f'second {shown} shows second {original}', far < 25, far)
    print('CHECK      parts: middle over time =',
          {s: at(frame('parts', s), 20, 20) for s in (1.8, 2.1, 2.5, 3, 3.5, 3.9, 4.2)})
    middle = frame('parts', 3)
    blue, bar = at(middle, 20, 20), at(middle, 20, 36)
    expect('parts', 'the wide video is whole, with black around it',
           blue[2] > 200 and blue[0] < 60 and max(bar) < 40, (blue, bar))
    labels = [at(frame('parts', second), 5, 5) for second in (1, 3, 5)]
    expect('parts', 'label in the same place on all parts',
           all(r > 200 and g < 60 and b > 200 for r, g, b in labels), labels)
    sound = [loudness('parts', 440, start, 1) for start in (0.5, 2.5, 4.5)]
    expect('parts', 'sound only where the videos have it',
           sound[0] > sound[1] + 20 and sound[2] > sound[1] + 20, sound)
if check('backwards', normal, 4, 4) and plain:
    for shown, original in ((1, 5), (3, 3)):
        mine, theirs = [subprocess.check_output(
            ['ffmpeg', '-v', 'error', '-ss', str(second), '-i', f'{out}/{name}.mp4',
             '-frames:v', '1', '-vf', 'scale=40:40:flags=area',
             '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'])
            for name, second in (('backwards', shown), ('compress720', original))]
        far = round(sum(abs(a - b) for a, b in zip(mine, theirs)) / len(mine), 1)
        expect('backwards', f'second {shown} shows second {original}', far < 25, far)
    tones = [loudness('backwards', 1500, start, 0.7) for start in (0, 1.5, 3.2)]
    expect('backwards', 'voice only from 1 s to 3 s',
           tones[1] > tones[0] + 20 and tones[1] > tones[2] + 20, tones)
    own = loudness('backwards', 440, 1.2, 1.5)
    expect('backwards', "video's sound is off", own < tones[1] - 20, own)
if check('fade', normal, 4, 4) and plain:
    light_of = {second: round(sum(subprocess.check_output(
        ['ffmpeg', '-v', 'error', '-ss', str(second), '-i', f'{out}/fade.mp4',
         '-frames:v', '1', '-vf', 'scale=20:20:flags=area',
         '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'])) / 1200, 1)
        for second in (0.2, 1, 2, 3, 3.8)}
    expect('fade', 'dark only in the middle',
           all((value < 45) if second == 2 else (value > 60)
               for second, value in light_of.items()), light_of)
if check('voice', normal, 12, 4) and plain:
    before, during = loudness('voice', 1500, 0, 1.8), loudness('voice', 1500, 2.5, 2)
    expect('voice', 'voice starts at 2 s', during > before + 20, (before, during))
    own, original = loudness('voice', 440, 0, 1.8), loudness('compress720', 440, 0, 1.8)
    expect('voice', "video's sound turned down", -14 < own - original < -7,
           round(own - original, 1))
print('CHECK', 'ALL PASSED' if not problems else f'{problems} PROBLEMS')
sys.exit(bool(problems))
