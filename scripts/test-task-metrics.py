#!/usr/bin/env python3
"""Exercise task usage and real compaction configuration against a local fake provider."""
import json
import base64
import os
import queue
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class Provider(BaseHTTPRequestHandler):
    calls = 0

    def log_message(self, *_args):
        pass

    def do_POST(self):
        self.rfile.read(int(self.headers['Content-Length']))
        Provider.calls += 1
        first = Provider.calls == 1
        delta = {'role': 'assistant', 'content': 'Fixture reply'}
        if first:
            delta = {'role': 'assistant', 'tool_calls': [{'index': 0, 'id': 'call_fixture', 'type': 'function',
                     'function': {'name': 'bash', 'arguments': '{"command":"printf metrics-tool-ok"}'}}]}
        cached = 0 if first else (800 if Provider.calls == 2 else 900)
        chunks = [
            {'choices': [{'index': 0, 'delta': delta, 'finish_reason': None}]},
            {'choices': [{'index': 0, 'delta': {}, 'finish_reason': 'tool_calls' if first else 'stop'}]},
            {'choices': [], 'usage': {'prompt_tokens': 1000, 'completion_tokens': 30,
                                     'total_tokens': 1030, 'prompt_tokens_details': {'cached_tokens': cached}}},
        ]
        self.send_response(200)
        self.send_header('Content-Type', 'text/event-stream')
        self.end_headers()
        for chunk in chunks:
            chunk.update({'id': 'fixture-' + str(Provider.calls), 'object': 'chat.completion.chunk', 'model': 'fixture'})
            self.wfile.write(('data: ' + json.dumps(chunk) + '\n\n').encode())
        self.wfile.write(b'data: [DONE]\n\n')
        self.wfile.flush()


engine = str(Path(sys.argv[1]).resolve())
server = ThreadingHTTPServer(('127.0.0.1', 0), Provider)
threading.Thread(target=server.serve_forever, daemon=True).start()
with tempfile.TemporaryDirectory(prefix='omp-task-metrics-') as temp:
    root = Path(temp)
    agent = root / 'Agent'
    agent.mkdir()
    (agent / 'models.yml').write_text(json.dumps({'providers': {'desktop-fixture': {
        'baseUrl': 'http://127.0.0.1:' + str(server.server_port) + '/v1', 'apiKey': 'fixture-not-a-secret',
        'api': 'openai-completions', 'models': [{'id': 'fixture', 'name': 'Fixture', 'contextWindow': 200000,
                                              'maxTokens': 4096, 'reasoning': False, 'input': ['text']}],
    }}}))

    for mode, threshold, expected in [('percent', 80, 160000), ('tokens', 150000, 150000), ('off', 80, None)]:
        print('Checking task metrics:', mode, flush=True)
        env = dict(os.environ, PI_CODING_AGENT_DIR=str(agent), OMP_DESKTOP_ROOT=str(root / 'Data'),
                   PI_NATIVES_DIR=str(root / 'Data/Natives'))
        args = [engine, '--workspace', str(root), '--approval', 'write', '--model', 'desktop-fixture/fixture',
                '--compaction-mode', mode, '--compaction-threshold', str(threshold)]
        if mode != 'percent':
            args.append('--plan')
        process = subprocess.Popen(args,
                                   stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
        frames = queue.Queue()
        diagnostics = []

        def read_frames(stream, target):
            chunks = {}
            for line in stream:
                try:
                    frame = json.loads(line)
                    if frame.get('type') == 'rpc_chunk':
                        identifier = frame['chunkId']
                        if frame['index'] == 0:
                            chunks[identifier] = bytearray()
                        chunks[identifier].extend(base64.b64decode(frame['data']))
                        if frame['index'] + 1 < frame['count']:
                            continue
                        frame = json.loads(chunks.pop(identifier))
                    target.put(frame)
                except ValueError:
                    pass

        threading.Thread(target=read_frames, args=(process.stdout, frames), daemon=True).start()
        threading.Thread(target=lambda stream=process.stderr: diagnostics.extend(stream.readlines()), daemon=True).start()

        def send(kind, **fields):
            process.stdin.write((json.dumps({'type': kind, **fields}) + '\n').encode())
            process.stdin.flush()

        snapshots = []
        approvals = []
        command_output = []

        def wait_for(predicate):
            deadline = time.monotonic() + 60
            while time.monotonic() < deadline:
                try:
                    frame = frames.get(timeout=1)
                except queue.Empty:
                    assert process.poll() is None, b''.join(diagnostics).decode(errors='replace')
                    continue
                if frame.get('statusKey') == 'omp.task-metrics':
                    snapshots.append(json.loads(frame['statusText']))
                if frame.get('type') == 'command_output':
                    command_output.append(frame['text'])
                if frame.get('method') == 'select' and 'Deny' in frame.get('options', []):
                    once = next((label for label in frame['options'] if label in ('Approve Once', 'Approve')), None)
                    assert once, frame
                    approvals.append(frame)
                    send('extension_ui_response', id=frame['id'], value=once)
                if predicate(frame):
                    return frame
            raise TimeoutError(b''.join(diagnostics).decode(errors='replace'))

        def rpc(kind, **fields):
            identifier = kind + str(time.monotonic_ns())
            send(kind, id=identifier, **fields)
            response = wait_for(lambda f: f.get('type') == 'response' and f.get('id') == identifier)
            assert response['success'], response
            return response.get('data', {})

        try:
            send('get_state', id='state')
            state = wait_for(lambda f: f.get('id') == 'state')['data']
            assert snapshots, 'Built-in extension did not load in plan mode'
            assert snapshots[-1].get('compaction', {}).get('tokens') == expected, snapshots[-1]
            assert state['autoCompactionEnabled'] == (mode != 'off')
            if mode == 'percent':
                send('get_available_commands', id='commands')
                commands = wait_for(lambda f: f.get('id') == 'commands')['data']['commands']
                assert any(c['name'] == 'compact' for c in commands)
                for text in ['/model', '/models']:
                    identifier = text.split()[0]
                    send('prompt', id=identifier, message=text)
                    result = wait_for(lambda f: f.get('id') == identifier and f.get('type') == 'response')
                    assert result['success'] and result['data']['agentInvoked'] is False, result
                assert command_output and Provider.calls == 0, ('Local slash verification failed', Provider.calls, command_output)
                send('clear_context', id='clear')
                assert wait_for(lambda f: f.get('id') == 'clear')['success']
                # Two model calls separated by a tool run belong to the same task.
                for task, expected_total, expected_cache in [(1, 2060, 800), (2, 3090, 1700)]:
                    send('prompt', id='prompt-' + str(task), message='Run fixture task ' + str(task))
                    wait_for(lambda f: f.get('type') == 'session_settled')
                    usage = snapshots[-1]['usage']
                    assert usage['input'] + usage['output'] + usage['cacheRead'] + usage['cacheWrite'] == expected_total, snapshots
                    assert usage['cacheRead'] == expected_cache, snapshots
                    assert snapshots[-1]['context']['tokens'] > 0
                assert approvals, 'The fixture did not exercise the real select-based permission request'
                # Side questions and their follow-ups stay outside the main transcript.
                before = rpc('get_messages')['messages']
                topic_id = None
                for question in ['Explain this fixture', 'Explain a little more']:
                    fields = {'question': question}
                    if topic_id:
                        fields['recordId'] = topic_id
                    topic_id = rpc('btw', **fields)['record']['id']
                    final = wait_for(lambda f: f.get('type') == 'btw_record'
                                     and f['record']['id'] == topic_id
                                     and (f['record'].get('followUps') or [f['record']])[-1]['status'] != 'running')
                    latest = (final['record'].get('followUps') or [final['record']])[-1]
                    assert latest['status'] == 'complete' and latest['answer'], final
                assert rpc('get_messages')['messages'] == before, 'BTW polluted the main conversation'
                assert any(r['id'] == topic_id and r.get('followUps') for r in rpc('get_btw_history')['records'])

                def entries(tree):
                    stack, result = list(tree), []
                    while stack:
                        node = stack.pop()
                        result.append(node['entry'])
                        stack.extend(reversed(node['children']))
                    return result

                def text(message):
                    content = message.get('content', '')
                    return content if isinstance(content, str) else ''.join(c.get('text', '') for c in content)

                original = entries(rpc('get_tree')['tree'])
                target = next(e for e in original if e.get('message', {}).get('role') == 'user'
                              and 'Run fixture task 2' in text(e['message']))
                answer = next(e for e in original if e.get('message', {}).get('role') == 'assistant'
                              and 'Fixture reply' in text(e['message']) and e.get('parentId') == target['id'])
                result = rpc('navigate_tree', entryId=target['id'], summarize=False)
                assert not result['cancelled'] and 'Run fixture task 2' in result['editorText']
                assert len(rpc('get_messages')['messages']) < len(before)
                assert any(e['id'] == answer['id'] for e in entries(rpc('get_tree')['tree'])), 'Old branch was lost'
                assert not rpc('navigate_tree', entryId=answer['id'], summarize=False)['cancelled']
                assert len(rpc('get_messages')['messages']) == len(before), 'Branch could not be restored'
        finally:
            process.stdin.close()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.terminate()
                process.wait(timeout=10)
server.shutdown()
print('Desktop integration passed: usage, approval, slash commands, compaction, BTW history/follow-ups, tree rewind/restore.')
