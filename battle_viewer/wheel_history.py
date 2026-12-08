"""Archive committed solo-climb spins while the game is running (build 27229087)."""
import json
import re
import time
from datetime import datetime, timezone
from pathlib import Path


DEFAULT = Path.home() / '.local/share/Steam/steamapps/compatdata/5200620/pfx/drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/Dungeonbound'
MASK = (1 << 64) - 1


def wheel_seed(run_seed, floor, wave, previous_spins):
    # GameState._derive_seed and stream_key; hash("wheel") observed in this build.
    key = floor * 1_000_000 + wave * 1000 + previous_spins
    x = (run_seed ^ (279127706 * -7046029254386353131) ^ (key * -4658895280553007687)) & MASK
    x = ((x ^ (x >> 30)) * -4658895280553007687) & MASK
    x = ((x ^ (x >> 27)) * -7723592293110705685) & MASK
    x ^= x >> 31
    return x if x < 1 << 63 else x - (1 << 64)


def save_state(path):
    data = json.loads(path.read_bytes())
    run = data.get('roguelite', {})
    if not run.get('active') or not re.fullmatch(r'[\w-]+', str(run.get('run_uid', ''))):
        return None
    return dict(uid=str(run['run_uid']), number=int(run.get('wheel_spins', 0)),
                gold=data.get('character_currency', {}).get(run.get('character_id')),
                round=run.get('round') or {})


def capture(directory, previous_state=None):
    try:
        before = save_state(directory / 'save.json.bak')
    except (FileNotFoundError, ValueError):
        before = None
    current = save_state(directory / 'save.json')
    for state in (before, current):
        if not state:
            continue
        rnd = state['round']
        spin = rnd.get('wheel_spin')
        if not isinstance(spin, dict) or not spin.get('id') or state['number'] < 1:
            continue
        archive = directory / 'wheel_history'
        archive.mkdir(exist_ok=True)
        file = archive / f"{state['uid']}_{state['number']}.json"
        if file.exists():
            continue
        delta = None
        if (previous_state and previous_state['uid'] == state['uid']
                and previous_state['round'].get('floor') == rnd.get('floor')
                and previous_state['number'] + 1 == state['number']
                and previous_state['gold'] is not None and state['gold'] is not None):
            delta = previous_state['gold'] - state['gold']
        floor, wave, seed = (rnd.get(key) for key in ('floor', 'wave', 'seed'))
        derived = None
        if None not in (floor, wave, seed):
            derived = str(wheel_seed(int(seed), int(floor), int(wave), state['number'] - 1))
        record = dict(run_uid=state['uid'], spin=state['number'], floor=floor, saved_wave=wave,
                      run_seed=seed, stream_seed_from_checkpoint=derived, segment=spin['id'],
                      secondary_roll=spin.get('roll'), reward_stake=spin.get('paid'),
                      saved_balance_decrease=delta, observed_at=datetime.now(timezone.utc).isoformat())
        temp = file.with_suffix('.tmp')
        temp.write_text(json.dumps(record, ensure_ascii=False, indent=2) + '\n')
        temp.replace(file)
    return current


def watch(directory):
    previous = None
    previous_state = None
    while True:
        try:
            stat = (directory / 'save.json').stat()
            version = (stat.st_ino, stat.st_mtime_ns, stat.st_size)
            if previous != version:
                previous_state = capture(directory, previous_state)
                previous = version
        except (OSError, ValueError):
            pass  # The save may be in the middle of replacement. Retry on the next poll.
        time.sleep(0.1)


if __name__ == '__main__':
    watch(DEFAULT)
