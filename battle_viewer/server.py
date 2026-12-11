"""Serve the local Dungeonbound battle archive using Python's standard library."""
import argparse
import json
import mimetypes
import re
import time
from datetime import datetime, timezone
from functools import lru_cache
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

WEB = Path(__file__).resolve().parent
DEFAULT = Path.home() / '.local/share/Steam/steamapps/compatdata/5200620/pfx/drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/Dungeonbound/battle_records'
SPRITES = WEB.parent / 'third_party/KyleDerZweite-dungeonbound/docs/planner/sprites'
RECORD = re.compile(r'(\d{4}-\d\d-\d\dT\d\d-\d\d-\d\d)_\d+_(\d+)_(\d+)\.jsonl')
OUTCOMES = {'squad_cleared': '胜利', 'player_died': '战败', 'battle_drawn': '平局'}


def route_preview(directory):
    live = directory / 'route_preview.json'
    if live.is_file():
        if time.time() - live.stat().st_mtime > 8:
            return {'waiting': False, 'source': 'idle'}
        return json.loads(live.read_bytes())
    preview = directory / 'route_reconstructed.json'
    save = directory / 'save.json'
    if preview.is_file() and save.is_file():
        snapshot = json.loads(preview.read_bytes())
        run = json.loads(save.read_bytes()).get('roguelite', {})
        round_data = run.get('round', {})
        if (run.get('active') and run.get('run_uid') == snapshot['run_uid']
                and round_data.get('seed') == snapshot['seed'] and not round_data.get('next_route')
                and run.get('climb_floor', -1) + 1 == snapshot['floor']):
            return snapshot
    return {'waiting': False, 'source': 'awaiting_reader'}


@lru_cache(maxsize=1)
def equipment_catalog():
    directory = WEB.parent / 'data/27229087'
    definitions = json.loads((directory / 'equipment.json').read_bytes())
    mechanics = json.loads((directory / 'equipment-mechanics.json').read_bytes())
    catalog = {}
    for item in definitions['items']:
        record = mechanics['by_item'][item['id']]
        effects = [effect for slot in record['trigger_slots'] for effect in slot['effects']]
        effects.extend(record['other_effects'])
        catalog[item['id']] = dict(build=definitions['steam_build_id'], definition=item,
                                   mechanics=record, effects={e['ref']: {
                                       key: mechanics['effects'][e['ref']][key]
                                       for key in ('resolution_zh', 'handler')
                                   } for e in effects})
    return catalog


def read_events(path):
    events = []
    skipped = 0
    with path.open('rb') as stream:
        for line in stream:
            if not line.endswith(b'\n'):
                break  # A recorder flush may be observed mid-line.
            try:
                row = json.loads(line)
                if not isinstance(row, dict) or not isinstance(row.get('event'), str):
                    raise ValueError('invalid event')
                events.append(row)
            except (UnicodeError, ValueError):
                skipped += 1
    return events, skipped


@lru_cache(maxsize=1024)
def summarize(path, mtime, size):
    match = RECORD.fullmatch(path.name)
    started = datetime.strptime(match[1], '%Y-%m-%dT%H-%M-%S').replace(tzinfo=timezone.utc)
    rows, skipped = read_events(path)
    enemies = []
    outcome = '未结算'
    for row in rows:
        if row['event'] == 'enemy_engaged':
            name = (row.get('enemy') or {}).get('display_name')
            if name and name not in enemies:
                enemies.append(name)
        outcome = OUTCOMES.get(row['event'], outcome)
    return dict(id=path.name, started=started.isoformat(), order=int(match[2]), number=int(match[3]),
                enemies=enemies, outcome=outcome, count=len(rows), skipped=skipped,
                elapsed=max((r.get('elapsed_us', 0) for r in rows), default=0), version=f'{mtime}-{size}')


class Handler(BaseHTTPRequestHandler):
    def send_body(self, data, content_type):
        self.send_response(200)
        self.send_header('Content-Type', content_type)
        self.send_header('Content-Length', str(len(data)))
        self.send_header('Cache-Control', 'no-cache')
        self.end_headers()
        self.wfile.write(data)

    def send_json(self, value):
        self.send_body(json.dumps(value, ensure_ascii=False).encode(), 'application/json; charset=utf-8')

    def do_GET(self):
        route = urlsplit(self.path).path
        try:
            if route == '/api/wheel-history':
                archive = self.server.records.parent / 'wheel_history'
                rows = [json.loads(p.read_bytes()) for p in archive.glob('*.json') if not p.is_symlink()]
                self.send_json(sorted(rows, key=lambda r: r['observed_at'], reverse=True))
                return
            if route == '/api/forge':
                snapshot = self.server.records.parent / 'forge_prediction.json'
                if snapshot.is_file() and time.time() - snapshot.stat().st_mtime < 10:
                    self.send_json(json.loads(snapshot.read_bytes()))
                else:
                    self.send_json({'status': 'offline'})
                return
            if route == '/api/wheel':
                snapshot = self.server.records.parent / 'wheel_prediction.json'
                if snapshot.is_file() and time.time() - snapshot.stat().st_mtime < 10:
                    self.send_json(json.loads(snapshot.read_bytes()))
                else:
                    self.send_json({'status': 'offline'})
                return
            if route == '/api/routes':
                self.send_json(route_preview(self.server.records.parent))
                return
            if route.startswith('/api/equipment/'):
                item = equipment_catalog().get(route.removeprefix('/api/equipment/'))
                self.send_json(item)
                return
            if route == '/api/battles':
                summaries = []
                for path in self.server.records.glob('*.jsonl'):
                    if RECORD.fullmatch(path.name) and not path.is_symlink():
                        try:
                            stat = path.stat()
                            summaries.append(summarize(path, stat.st_mtime_ns, stat.st_size))
                        except FileNotFoundError:
                            continue
                self.send_json(sorted(summaries, key=lambda b: (b['started'], b['order']), reverse=True))
                return
            name = route.removeprefix('/api/battles/')
            if route.startswith('/api/battles/') and RECORD.fullmatch(name):
                path = self.server.records / name
                if not path.is_symlink():
                    rows, skipped = read_events(path)
                    self.send_json({'events': rows, 'skipped': skipped})
                    return
            if route in ('/routes', '/forge', '/wheel'):
                path = WEB / (route[1:] + '.html')
            elif route in ('/', '/battles', '/app.js', '/routes.js', '/forge.js', '/wheel.js', '/style.css'):
                path = WEB / ('index.html' if route in ('/', '/battles') else route[1:])
            elif re.fullmatch(r'/sprites/[a-zA-Z0-9_-]+\.png', route):
                path = SPRITES / route.split('/')[-1]
            else:
                self.send_error(404)
                return
            self.send_body(path.read_bytes(), mimetypes.guess_type(path)[0] or 'application/octet-stream')
        except FileNotFoundError:
            self.send_error(404)
        except (BrokenPipeError, ConnectionResetError):
            pass
        except (OSError, ValueError):
            self.send_error(500, 'Cannot read the battle archive')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--records', type=Path, default=DEFAULT)
    parser.add_argument('--port', type=int, default=8765)
    args = parser.parse_args()
    with ThreadingHTTPServer(('127.0.0.1', args.port), Handler) as server:
        server.records = args.records
        print(f'http://127.0.0.1:{args.port}  {server.records}', flush=True)
        server.serve_forever()
