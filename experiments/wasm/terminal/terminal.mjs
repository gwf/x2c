import {Terminal} from './xterm.mjs';
import {FitAddon} from './addon-fit.mjs';

const template = document.createElement('template');
template.innerHTML = `
<link rel="stylesheet" href="${new URL('./xterm.css', import.meta.url)}">
<style>
  :host { display:block; height:26rem; background:#101416; color:#e6ece6;
    font:14px system-ui,sans-serif; color-scheme:dark; }
  section { display:flex; flex-direction:column; height:100%; }
  header { display:flex; align-items:center; gap:6px; padding:9px 12px;
    background:#1b2225; border-bottom:1px solid #313b3e; flex-wrap:wrap; }
  output { margin-right:auto; font-size:13px; display:flex; align-items:center; gap:8px; }
  output:before { content:''; width:7px; height:7px; border-radius:50%; background:#96a2ac; }
  [data-state=running]:before { background:#87e7ad; }
  [data-state=error]:before { background:#ff867e; }
  small { font:12px monospace; color:#afbcc0; margin-right:6px; }
  button { border:1px solid #3a464a; background:transparent; color:inherit;
    font:inherit; font-size:13px; padding:5px 9px; border-radius:5px; cursor:pointer; }
  button:hover:enabled { background:#334245; }
  button:disabled { opacity:.5; cursor:default; }
  main { flex:1; min-height:0; margin:12px; }
  pre { color:#ffada5; white-space:pre-wrap; overflow-wrap:anywhere; margin:0 12px 10px; }
  pre:empty { display:none; }
</style>
<section>
  <header>
    <output>Ready</output><small></small>
    <button id="run">Run</button><button id="stop" disabled>Stop</button>
    <button id="expand" aria-label="Toggle fullscreen" title="Toggle fullscreen">&#x26F6;</button>
  </header>
  <main></main><pre role="alert"></pre>
</section>`;

export class X2CTerminal extends HTMLElement {
  #worker;
  #term;
  #fit;
  #observer = new ResizeObserver(() => this.#fit?.fit());
  #last;
  #loaded;

  constructor() {
    super();
    const root = this.attachShadow({mode:'open'});
    const fragment = template.content.cloneNode(true);
    const link = fragment.querySelector('link');
    this.#loaded = new Promise(resolve => {
      link.onload = link.onerror = resolve;
    });
    root.append(fragment);
    root.querySelector('#run').onclick = () => this.run(...(this.#last ?? []));
    root.querySelector('#stop').onclick = () => this.stop();
    const expand = root.querySelector('#expand');
    expand.hidden = !document.fullscreenEnabled;
    expand.onclick = async () => {
      if (document.fullscreenElement === this) await document.exitFullscreen();
      else await this.requestFullscreen();
      this.focus();
    };
  }

  connectedCallback() {
    this.#observer.observe(this.shadowRoot.querySelector('main'));
    if (this.hasAttribute('autoplay')) this.run();
  }

  disconnectedCallback() {
    this.#observer.disconnect();
    this.stop();
    this.#term?.dispose();
    this.#term = this.#fit = null;
  }

  focus() { this.#term?.focus(); }

  #state(state, label, detail = {}) {
    const root = this.shadowRoot;
    const status = root.querySelector('output');
    status.dataset.state = state;
    status.textContent = label;
    root.querySelector('#stop').disabled = !this.#worker;
    root.querySelector('#run').textContent = this.#worker ? 'Restart' : 'Run';
    root.querySelector('pre').textContent = detail.error ?? '';
    this.dispatchEvent(new CustomEvent('terminal-state', {detail:{state, ...detail}}));
  }

  #finish(...status) {
    this.#worker?.terminate();
    this.#worker = null;
    if (this.#term) this.#term.options.disableStdin = true;
    this.#state(...status);
  }

  stop() {
    if (this.#worker) this.#finish('stopped', 'Stopped');
  }

  async run(src = this.getAttribute('src'), args = []) {
    if (!src) throw Error('Provide a terminal module URL.');
    const url = new URL(src, this.baseURI).href;
    this.#last = [url, args];
    this.#worker?.terminate();
    this.#term?.dispose();
    this.#term = this.#fit = null;
    const worker = this.#worker = new Worker(new URL('./terminal-worker.mjs', import.meta.url),
      {type:'module'});
    this.#state('loading', 'Starting');
    const fail = error => {
      if (worker === this.#worker) this.#finish('error', 'Failed', {error});
    };
    worker.onerror = event => fail(event.message || 'Could not load the terminal worker.');
    await this.#loaded;
    if (worker !== this.#worker) return;
    const term = this.#term = new Terminal({
      fontFamily:'Menlo, Consolas, monospace', fontSize:15, lineHeight:1.12,
      theme:{background:'#101416', foreground:'#e6ece6', cursor:'#95efba',
        green:'#76dca2', brightGreen:'#8fe9b0', blue:'#3862a0', cyan:'#71ced6'}
    });
    const fit = this.#fit = new FitAddon();
    term.loadAddon(fit);
    const main = this.shadowRoot.querySelector('main');
    main.replaceChildren();
    term.open(main);
    const size = this.shadowRoot.querySelector('small');
    const measure = () => { size.textContent = term.cols + ' \u00d7 ' + term.rows; };
    term.onResize(measure);
    measure();
    fit.fit();
    term.focus();
    term.onData(value => worker.postMessage({type:'input', value}));
    term.onBinary(value => worker.postMessage({type:'binary', value}));
    term.onResize(value => worker.postMessage({type:'resize', value}));
    worker.onmessage = ({data}) => {
      if (worker !== this.#worker) return;
      if (data.bytes) term.write(data.bytes, () => worker.postMessage({ack:true}));
      else if (data.error) fail(data.error);
      else if (data.running) this.#state('running', 'Running');
      else this.#finish('exited', 'Exit ' + data.code, {code:data.code});
    };
    worker.postMessage({src:url, args, size:{cols:term.cols, rows:term.rows}});
  }
}

customElements.define('x2c-terminal', X2CTerminal);
