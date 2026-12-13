// Mock Web Bluetooth for testing SprintShift in a browser without hardware.
// Usage: serve the project folder over http (e.g. python3 -m http.server), open sprintshift.html,
// then in the DevTools console run:
//   const s = document.createElement('script'); s.src = 'tools/mockble.js'; document.head.append(s);
// Connect buttons then pair with fake devices. Drive them from the console, e.g.:
//   mock.bike.emit([0x44,0x00, 0x10,0x0E, 0xB4,0x00, 0xFA,0x00])  // FTMS: 36 km/h, 90 rpm, 250 W
//   mock.clickN.emit([0x37,0x08,0x00,0x10,0x01])                  // Zwift Click: + pressed
//   mock.trainer.drop()                                            // simulate a lost connection
//   mock.trainer.failConnects = 2                                  // next 2 reconnects fail
//   mock.nextTrainer = mock.fecTrainer                             // pair a Tacx FE-C-only trainer next
(function(){
  const dv = (arr) => new DataView(new Uint8Array(arr).buffer);
  class Char extends EventTarget {
    constructor(uuid, opts={}) { super(); this.uuid=uuid; this.writes=[]; this.opts=opts; this.value=null; this.notifying=false; }
    async startNotifications(){ this.notifying=true; return this; }
    async readValue(){ return this.opts.read ? dv(this.opts.read) : dv([]); }
    async writeValue(p){ const b=[...new Uint8Array(p.buffer||p, p.byteOffset||0, p.byteLength)]; this.writes.push(b); if (this.opts.onWrite) setTimeout(()=>this.opts.onWrite(b,this),15); }
    emit(arr){ this.value=dv(arr); this.dispatchEvent(new Event('characteristicvaluechanged')); }
  }
  class Device extends EventTarget {
    constructor(name, services){ super(); this.name=name; this.services=services; this.failConnects=0; this.connectCount=0;
      const dev=this;
      this.gatt={ connected:false,
        async connect(){ if (dev.failConnects>0){ dev.failConnects--; throw new Error('mock: out of range'); } dev.connectCount++; this.connected=true; return this; },
        disconnect(){ if(!this.connected) return; this.connected=false; setTimeout(()=>dev.dispatchEvent(new Event('gattserverdisconnected')),0); },
        async getPrimaryService(u){ const s=dev.services[String(u)]; if(!s) throw new Error('mock: no service '+u); return { getCharacteristic: async (c)=>{ const ch=s[String(c)]; if(!ch) throw new Error('mock: no char '+c); return ch; } }; }
      };
    }
    drop(){ this.gatt.connected=false; this.dispatchEvent(new Event('gattserverdisconnected')); }
  }
  const ctrlResult = { code: 1 };
  const ctrl = new Char('2ad9', { onWrite:(b,ch)=>{ ch.emit([0x80, b[0], b[0]===0x00 ? 1 : ctrlResult.code]); if (ctrlResult.code!==1 && b[0]!==0x00) ctrlResult.code=1; } });
  const bike = new Char('2ad2');
  const trainer = new Device('Tacx Neo 2T MOCK', { [String(0x1826)]: { [String(0x2AD9)]: ctrl, [String(0x2AD2)]: bike, [String(0x2AD8)]: new Char('2ad8',{read:[0,0, 0xD0,0x07, 1,0]}), [String(0x2AD6)]: new Char('2ad6',{read:[0,0,0xE8,0x03,0x0A,0]}) } });
  const fecW = new Char('fec3'), fecN = new Char('fec2');
  const fecTrainer = new Device('JetBlack FEC MOCK', { '6e40fec1-b5a3-f393-e0a9-e50e24dcca9e': { '6e40fec2-b5a3-f393-e0a9-e50e24dcca9e': fecN, '6e40fec3-b5a3-f393-e0a9-e50e24dcca9e': fecW } });
  const clickN = new Char('c2'), clickW = new Char('c3');
  const click = new Device('Zwift Click MOCK', { '00000001-19ca-4651-86e5-fa29dcdd09d1': { '00000002-19ca-4651-86e5-fa29dcdd09d1': clickN, '00000003-19ca-4651-86e5-fa29dcdd09d1': clickW } });
  const hrC = new Char('2a37');
  const hr = new Device('HRM MOCK', { [String(0x180D)]: { [String(0x2A37)]: hrC } });
  window.mock = { trainer, fecTrainer, click, hr, ctrl, bike, fecW, fecN, clickN, clickW, hrC, ctrlResult, nextTrainer: trainer };
  Object.defineProperty(navigator, 'bluetooth', { configurable:true, value: {
    async requestDevice(opts){ const s=JSON.stringify(opts.filters); if (s.includes('19ca')) return click; if (s.includes(String(0x180D))) return hr; return window.mock.nextTrainer; }
  }});
})();
