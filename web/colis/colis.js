/* AERION — colis du jeu : téléchargement en tâche de fond, ouverture hors du fil du jeu, garde dans l'appareil.
 * Le même fichier sert à la page (gestion) et au travailleur (téléchargement, décompression, remise en place des modèles).
 * Décompression Zstandard : fzstd 0.1.1, © 2020 Arjun Barrett, licence MIT (ajouté par tools/web_postprocess.py). */
(function () {
	'use strict';
	const PAGE = typeof window !== 'undefined' && typeof document !== 'undefined';
	const CACHE = 'aerion-colis-1';

	/* ---------------------------------------------------------------- remise en place (l'inverse de tools/colis/filtres.py) */
	const f32 = new Float32Array(1);
	const f32o = new Uint8Array(f32.buffer);

	function champs(a, debut, n, regl) {
		const nb = regl.length / 3;
		let pas = 0;
		for (let i = 0; i < nb; i++) { pas += regl[3 * i]; }
		const e = a.slice(debut, debut + n * pas);
		let lu = 0;
		let ou = debut;
		const petits = [];
		for (let i = 0; i < nb; i++) {
			const s = regl[3 * i], maniere = regl[3 * i + 1], p = regl[3 * i + 2];
			let v = 0;
			if (maniere === 3) {
				const x = petits[i - 3], y = petits[i - 2], z = petits[i - 1];
				for (let k = 0, o = ou; k < n; k++, o += pas) { const w = 255 - x[k] - y[k] - z[k]; a[o] = w; a[o + 1] = w; }
			} else if (s === 1) {
				for (let k = 0, o = ou; k < n; k++, o += pas) { const c = e[lu + k]; v = (v + ((c >>> 1) ^ -(c & 1))) & 255; a[o] = v; }
			} else if (s === 2) {
				const h = lu + n;
				if (maniere === 2) {
					const m = (1 << p) - 1, r = m >> 1, g = p === 8 ? new Uint8Array(n) : null;
					for (let k = 0, o = ou; k < n; k++, o += pas) {
						const c = e[lu + k] | (e[h + k] << 8);
						v = (v + ((c >>> 1) ^ -(c & 1))) & 65535;
						if (g) { g[k] = v; }
						const w = ((v * 65535 + r) / m) | 0;
						a[o] = w; a[o + 1] = w >>> 8;
					}
					petits[i] = g;
				} else {
					for (let k = 0, o = ou; k < n; k++, o += pas) {
						const c = e[lu + k] | (e[h + k] << 8);
						v = (v + ((c >>> 1) ^ -(c & 1))) & 65535;
						a[o] = v; a[o + 1] = v >>> 8;
					}
				}
			} else {
				const h = lu + n, t = h + n, q = t + n, g = maniere === 1 ? Math.pow(2, -p) : 0;
				for (let k = 0, o = ou; k < n; k++, o += pas) {
					const c = e[lu + k] | (e[h + k] << 8) | (e[t + k] << 16) | (e[q + k] << 24);
					v = (v + ((c >>> 1) ^ -(c & 1))) | 0;
					if (g) {
						f32[0] = v * g;
						a[o] = f32o[0]; a[o + 1] = f32o[1]; a[o + 2] = f32o[2]; a[o + 3] = f32o[3];
					} else {
						a[o] = v; a[o + 1] = v >>> 8; a[o + 2] = v >>> 16; a[o + 3] = v >>> 24;
					}
				}
			}
			lu += n * s;
			ou += s;
		}
	}

	function triangles(a, debut, nb, regl) {
		const s = regl[0], n = regl[1], moitie = n >> 1;
		const e = a.slice(debut, debut + nb * s);
		const r = new Int32Array(16);
		let combien = 0, suivant = 0, dernier = 0;
		for (let k = 0, o = debut; k < nb; k++, o += s) {
			let c = e[k] | (e[nb + k] << 8);
			if (s === 4) { c |= (e[2 * nb + k] << 16) | (e[3 * nb + k] << 24); }
			let v;
			if (c > 0 && c <= 16) {
				v = r[c - 1];
			} else {
				if (c === 0) {
					v = suivant++;
				} else {
					c -= 17;
					v = (dernier + ((c >>> 1) ^ -(c & 1))) % n;
					if (v < 0) { v += n; }
					dernier = v;
				}
				if (combien < 16) { combien++; }
				for (let i = combien - 1; i > 0; i--) { r[i] = r[i - 1]; }
				r[0] = v;
			}
			a[o] = v; a[o + 1] = v >>> 8;
			if (s === 4) { a[o + 2] = v >>> 16; a[o + 3] = v >>> 24; }
		}
	}

	function nappe(a, debut, lignes, regl) {
		const l = regl[0], n = lignes * l;
		const e = a.slice(debut, debut + n * 4);
		const v = new Int32Array(n);
		for (let k = 0; k < n; k++) {
			const c = e[k] | (e[n + k] << 8) | (e[2 * n + k] << 16) | (e[3 * n + k] << 24);
			const d = (c >>> 1) ^ -(c & 1), x = k % l;
			v[k] = d + (k < l ? (x ? v[k - 1] : 0) : (x ? v[k - 1] + v[k - l] - v[k - l - 1] : v[k - l]));
		}
		a.set(new Uint8Array(v.buffer), debut);
	}

	function remettre(a, fiches) {
		const f = new Uint32Array(fiches.buffer.slice(fiches.byteOffset, fiches.byteOffset + fiches.byteLength));
		for (let p = 0; p < f.length;) {
			const genre = f[p], debut = f[p + 1], n = f[p + 2], k = f[p + 3], regl = f.subarray(p + 4, p + 4 + k);
			if (genre === 1) { champs(a, debut, n, regl); } else if (genre === 2) { triangles(a, debut, n, regl); } else { nappe(a, debut, n, regl); }
			p += 4 + k;
		}
	}

	/* Ouvre un colis au fur et à mesure qu'il arrive : donner(octets) puis finir() → octets du paquet Godot. */
	function ouvreur(decompresser) {
		let attente = [], taille = 0, table = null, sortie = null, fiches = null, bloc = 0, ecrit = 0;
		function prendre(n) {
			const r = new Uint8Array(n);
			let o = 0;
			while (o < n) {
				const t = attente[0], m = Math.min(t.length, n - o);
				r.set(m === t.length ? t : t.subarray(0, m), o);
				o += m;
				if (m === t.length) { attente.shift(); } else { attente[0] = t.subarray(m); }
			}
			taille -= n;
			return r;
		}
		function avancer() {
			if (!table) {
				if (taille < 12) { return; }
				const t = prendre(12), d = new DataView(t.buffer);
				if (d.getUint32(0, true) !== 0x31434541) { throw new Error('colis illisible'); }
				sortie = new Uint8Array(d.getUint32(4, true));
				table = { n: d.getUint32(8, true), l: null };
			}
			if (!table.l) {
				if (taille < table.n * 12) { return; }
				table.l = new Uint32Array(prendre(table.n * 12).buffer);
			}
			while (bloc < table.n && taille >= table.l[3 * bloc + 1]) {
				const brut = table.l[3 * bloc], c = prendre(table.l[3 * bloc + 1]), serre = table.l[3 * bloc + 2];
				if (bloc === 0) {
					fiches = serre ? decompresser(c, new Uint8Array(brut)) : c;
				} else {
					if (serre) { decompresser(c, sortie.subarray(ecrit, ecrit + brut)); } else { sortie.set(c, ecrit); }
					ecrit += brut;
				}
				bloc++;
			}
		}
		return {
			donner(o) { attente.push(o); taille += o.length; avancer(); },
			finir() {
				if (!table || !table.l || bloc !== table.n || ecrit !== sortie.length) { throw new Error('colis incomplet'); }
				remettre(sortie, fiches);
				return sortie;
			},
		};
	}

	if (!PAGE) {
		/* ------------------------------------------------------------------------------------------------- travailleur */
		if (typeof module !== 'undefined') { module.exports = { ouvreur }; return; }
		!function(f){typeof module!='undefined'&&typeof exports=='object'?module.exports=f():typeof define!='undefined'&&define.amd?define(['fzstd',f]):(typeof self!='undefined'?self:this).fzstd=f()}(function(){var _e={};"use strict";var r=ArrayBuffer,t=Uint8Array,e=Uint16Array,n=Int16Array,a=Uint32Array,s=Int32Array,i=function(r,e,n){if(t.prototype.slice)return t.prototype.slice.call(r,e,n);(null==e||e<0)&&(e=0),(null==n||n>r.length)&&(n=r.length);var a=new t(n-e);return a.set(r.subarray(e,n)),a},o=function(r,e,n,a){if(t.prototype.fill)return t.prototype.fill.call(r,e,n,a);for((null==n||n<0)&&(n=0),(null==a||a>r.length)&&(a=r.length);n<a;++n)r[n]=e;return r},u=function(r,e,n,a){if(t.prototype.copyWithin)return t.prototype.copyWithin.call(r,e,n,a);for((null==n||n<0)&&(n=0),(null==a||a>r.length)&&(a=r.length);n<a;)r[e++]=r[n++]};_e.ZstdErrorCode={InvalidData:0,WindowSizeTooLarge:1,InvalidBlockType:2,FSEAccuracyTooHigh:3,DistanceTooFarBack:4,UnexpectedEOF:5};var h=["invalid zstd data","window size too large (>2046MB)","invalid block type","FSE accuracy too high","match distance too far back","unexpected EOF"],f=function(r,t,e){var n=Error(t||h[r]);if(n.code=r,Error.captureStackTrace&&Error.captureStackTrace(n,f),!e)throw n;return n},l=function(r,t,e){for(var n=0,a=0;n<e;++n)a|=r[t++]<<(n<<3);return a},v=function(r,t){return(r[t]|r[t+1]<<8|r[t+2]<<16|r[t+3]<<24)>>>0},c=function(r,e){var n=r[0]|r[1]<<8|r[2]<<16;if(3126568==n&&253==r[3]){var a=r[4],i=a>>5&1,o=a>>2&1,u=3&a,h=a>>6;8&a&&f(0);var c=6-i,b=3==u?4:u,y=l(r,c,b),p=h?1<<h:i,w=l(r,c+=b,p)+(1==h&&256),g=w;if(!i){var d=1<<10+(r[5]>>3);g=d+(d>>3)*(7&r[5])}g>2145386496&&f(1);var m=new t((1==e?w||g:e?0:g)+12);return m[0]=1,m[4]=4,m[8]=8,{b:c+p,y:0,l:0,d:y,w:e&&1!=e?e:m.subarray(12),e:g,o:new s(m.buffer,0,3),u:w,c:o,m:Math.min(131072,g)}}if(25481893==(n>>4|r[3]<<20))return v(r,4)+8;f(0)},b=function(r){for(var t=0;1<<t<=r;++t);return t-1},y=function(a,s,i){var o=4+(s<<3),u=5+(15&a[s]);u>i&&f(3);for(var h=1<<u,l=h,v=-1,c=-1,y=-1,p=h,w=new r(512+(h<<2)),g=new n(w,0,256),d=new e(w,0,256),m=new e(w,512,h),z=512+(h<<1),E=new t(w,z,h),k=new t(w,z+h);v<255&&l>0;){var A=b(l+1),T=o>>3,x=(1<<A+1)-1,F=(a[T]|a[T+1]<<8|a[T+2]<<16)>>(7&o)&x,S=(1<<A)-1,B=x-l-1,I=F&S;if(I<B?(o+=A,F=I):(o+=A+1,F>S&&(F-=B)),g[++v]=--F,-1==F?(l+=F,E[--p]=v):l-=F,!F)do{var U=o>>3;c=(a[U]|a[U+1]<<8)>>(7&o)&3,o+=2,v+=c}while(3==c)}(v>255||l)&&f(0);for(var D=0,M=(h>>1)+(h>>3)+3,W=h-1,O=0;O<=v;++O){var j=g[O];if(j<1)d[O]=-j;else for(y=0;y<j;++y){E[D]=O;do{D=D+M&W}while(D>=p)}}for(D&&f(0),y=0;y<h;++y){var C=d[E[y]]++,H=k[y]=u-b(C);m[y]=(C<<H)-h}return[o+7>>3,{b:u,s:E,n:k,t:m}]},p=function(r,n){var a=0,s=-1,i=new t(292),u=r[n],h=i.subarray(0,256),l=i.subarray(256,268),v=new e(i.buffer,268);if(u<128){var c=y(r,n+1,6),p=c[1],w=c[0]<<3,g=r[n+=u];g||f(0);for(var d=0,m=0,z=p.b,E=z,k=(++n<<3)-8+b(g);!((k-=z)<w);){var A=k>>3;if(h[++s]=p.s[d+=(r[A]|r[A+1]<<8)>>(7&k)&(1<<z)-1],(k-=E)<w)break;h[++s]=p.s[m+=(r[A=k>>3]|r[A+1]<<8)>>(7&k)&(1<<E)-1],z=p.n[d],d=p.t[d],E=p.n[m],m=p.t[m]}++s>255&&f(0)}else{for(s=u-127;a<s;a+=2){var T=r[++n];h[a]=T>>4,h[a+1]=15&T}++n}var x=0;for(a=0;a<s;++a)(I=h[a])>11&&f(0),x+=I&&1<<I-1;var F=b(x)+1,S=1<<F,B=S-x;for(B&B-1&&f(0),h[s++]=b(B)+1,a=0;a<s;++a){var I;++l[h[a]=(I=h[a])&&F+1-I]}var U=new t(S<<1),D=U.subarray(0,S),M=U.subarray(S);for(v[F]=0,a=F;a>0;--a){var W=v[a];o(M,a,W,v[a-1]=W+l[a]*(1<<F-a))}for(v[0]!=S&&f(0),a=0;a<s;++a){var O=h[a];if(O){var j=v[O];o(D,a,j,v[O]=j+(1<<F-O))}}return[n,{n:M,b:F,s:D}]},w=y(new t([81,16,99,140,49,198,24,99,12,33,196,24,99,102,102,134,70,146,4]),0,6)[1],g=y(new t([33,20,196,24,99,140,33,132,16,66,8,33,132,16,66,8,33,68,68,68,68,68,68,68,68,36,9]),0,6)[1],d=y(new t([32,132,16,66,102,70,68,68,68,68,36,73,2]),0,5)[1],m=function(r,t){for(var e=r.length,n=new s(e),a=0;a<e;++a)n[a]=t,t+=1<<r[a];return n},z=new t(new s([0,0,0,0,16843009,50528770,134678020,202050057,269422093]).buffer,0,36),E=m(z,0),k=new t(new s([0,0,0,0,0,0,0,0,16843009,50528770,117769220,185207048,252579084,16]).buffer,0,53),A=m(k,3),T=function(r,t,e){var n=r.length,a=t.length,s=r[n-1],i=(1<<e.b)-1,o=-e.b;s||f(0);for(var u=0,h=e.b,l=(n<<3)-8+b(s)-h,v=-1;l>o&&v<a;){var c=l>>3;t[++v]=e.s[u=(u<<h|(r[c]|r[c+1]<<8|r[c+2]<<16)>>(7&l))&i],l-=h=e.n[u]}l==o&&v+1==a||f(0)},x=function(r,t,e){var n=6,a=t.length+3>>2,s=a<<1,i=a+s;T(r.subarray(n,n+=r[0]|r[1]<<8),t.subarray(0,a),e),T(r.subarray(n,n+=r[2]|r[3]<<8),t.subarray(a,s),e),T(r.subarray(n,n+=r[4]|r[5]<<8),t.subarray(s,i),e),T(r.subarray(n),t.subarray(i),e)},F=function(r,n,a){var s,u=n.b,h=r[u],l=h>>1&3;n.l=1&h;var v=h>>3|r[u+1]<<5|r[u+2]<<13,c=(u+=3)+v;if(1==l){if(u>=r.length)return;return n.b=u+1,a?(o(a,r[u],n.y,n.y+=v),a):o(new t(v),r[u])}if(!(c>r.length)){if(0==l)return n.b=c,a?(a.set(r.subarray(u,c),n.y),n.y+=v,a):i(r,u,c);if(2==l){var m=r[u],F=3&m,S=m>>2&3,B=m>>4,I=0,U=0;F<2?1&S?B|=r[++u]<<4|(2&S&&r[++u]<<12):B=m>>3:(U=S,S<2?(B|=(63&r[++u])<<4,I=r[u]>>6|r[++u]<<2):2==S?(B|=r[++u]<<4|(3&r[++u])<<12,I=r[u]>>2|r[++u]<<6):(B|=r[++u]<<4|(63&r[++u])<<12,I=r[u]>>6|r[++u]<<2|r[++u]<<10)),++u;var D=a?a.subarray(n.y,n.y+n.m):new t(n.m),M=D.length-B;if(0==F)D.set(r.subarray(u,u+=B),M);else if(1==F)o(D,r[u++],M);else{var W=n.h;if(2==F){var O=p(r,u);I+=u-(u=O[0]),n.h=W=O[1]}else W||f(0);(U?x:T)(r.subarray(u,u+=I),D.subarray(M),W)}var j=r[u++];if(j){255==j?j=32512+(r[u++]|r[u++]<<8):j>127&&(j=j-128<<8|r[u++]);var C=r[u++];3&C&&f(0);for(var H=[g,d,w],L=2;L>-1;--L){var Z=C>>2+(L<<1)&3;if(1==Z){var q=new t([0,0,r[u++]]);H[L]={s:q.subarray(2,3),n:q.subarray(0,1),t:new e(q.buffer,0,1),b:0}}else 2==Z?(u=(s=y(r,u,9-(1&L)))[0],H[L]=s[1]):3==Z&&(n.t||f(0),H[L]=n.t[L])}var G=n.t=H,J=G[0],K=G[1],N=G[2],P=r[c-1];P||f(0);var Q=(c<<3)-8+b(P)-N.b,R=Q>>3,V=0,X=(r[R]|r[R+1]<<8)>>(7&Q)&(1<<N.b)-1,Y=(r[R=(Q-=K.b)>>3]|r[R+1]<<8)>>(7&Q)&(1<<K.b)-1,$=(r[R=(Q-=J.b)>>3]|r[R+1]<<8)>>(7&Q)&(1<<J.b)-1;for(++j;--j;){var _=N.s[X],rr=N.n[X],tr=J.s[$],er=J.n[$],nr=K.s[Y],ar=K.n[Y],sr=1<<nr,ir=sr+((r[R=(Q-=nr)>>3]|r[R+1]<<8|r[R+2]<<16|r[R+3]<<24)>>>(7&Q)&sr-1);R=(Q-=k[tr])>>3;var or=A[tr]+((r[R]|r[R+1]<<8|r[R+2]<<16)>>(7&Q)&(1<<k[tr])-1);R=(Q-=z[_])>>3;var ur=E[_]+((r[R]|r[R+1]<<8|r[R+2]<<16)>>(7&Q)&(1<<z[_])-1);if(R=(Q-=rr)>>3,X=N.t[X]+((r[R]|r[R+1]<<8)>>(7&Q)&(1<<rr)-1),R=(Q-=er)>>3,$=J.t[$]+((r[R]|r[R+1]<<8)>>(7&Q)&(1<<er)-1),R=(Q-=ar)>>3,Y=K.t[Y]+((r[R]|r[R+1]<<8)>>(7&Q)&(1<<ar)-1),ir>3)n.o[2]=n.o[1],n.o[1]=n.o[0],n.o[0]=ir-=3;else{var hr=ir-(0!=ur);hr?(ir=3==hr?n.o[0]-1:n.o[hr],hr>1&&(n.o[2]=n.o[1]),n.o[1]=n.o[0],n.o[0]=ir):ir=n.o[0]}for(L=0;L<ur;++L)D[V+L]=D[M+L];M+=ur;var fr=(V+=ur)-ir;if(fr<0){var lr=-fr,vr=n.e+fr;for(lr>or&&(lr=or),L=0;L<lr;++L)D[V+L]=n.w[vr+L];V+=lr,or-=lr,fr=0}for(L=0;L<or;++L)D[V+L]=D[fr+L];V+=or}if(V!=M)for(;M<D.length;)D[V++]=D[M++];else V=D.length;a?n.y+=V:D=i(D,0,V)}else if(a){if(n.y+=B,M)for(L=0;L<B;++L)D[L]=D[M+L]}else M&&(D=i(D,M));return n.b=c,D}f(2)}},S=function(r,e){if(1==r.length)return r[0];for(var n=new t(e),a=0,s=0;a<r.length;++a){var i=r[a];n.set(i,s),s+=i.length}return n};function B(r,t){for(var e=[],n=+!t,a=0,s=0;r.length;){var i=c(r,n||t);if("object"==typeof i){for(n?(t=null,i.w.length==i.u&&(e.push(t=i.w),s+=i.u)):(e.push(t),i.e=0);!i.l;){var o=F(r,i,t);o||f(5),t?i.e=i.y:(e.push(o),s+=o.length,u(i.w,0,o.length),i.w.set(o,i.w.length-o.length))}a=i.b+4*i.c}else a=i;r=r.subarray(a)}return S(e,s)}_e.decompress=B;var I=function(){function r(r){this.ondata=r,this.c=[],this.l=0,this.z=0}return r.prototype.push=function(r,e){if("number"==typeof this.s){var n=Math.min(r.length,this.s);r=r.subarray(n),this.s-=n}var a=r.length+this.l;if(!this.s){if(e){if(!a)return void this.ondata(new t(0),!0);a<5&&f(5)}else if(a<18)return this.c.push(r),void(this.l=a);if(this.l&&(this.c.push(r),r=S(this.c,a),this.c=[],this.l=0),"number"==typeof(this.s=c(r)))return this.push(r,e)}if("number"!=typeof this.s){if(a<(this.z||3))return e&&f(5),this.c.push(r),void(this.l=a);if(this.l&&(this.c.push(r),r=S(this.c,a),this.c=[],this.l=0),!this.z&&a<(this.z=2&r[this.s.b]?4:3+(r[this.s.b]>>3|r[this.s.b+1]<<5|r[this.s.b+2]<<13)))return e&&f(5),this.c.push(r),void(this.l=a);for(this.z=0;;){var s=F(r,this.s);if(!s){e&&f(5);var i=r.subarray(this.s.b);return this.s.b=0,this.c.push(i),void(this.l+=i.length)}if(this.ondata(s,!1),u(this.s.w,0,s.length),this.s.w.set(s,this.s.w.length-s.length),this.s.l){var o=r.subarray(this.s.b);return this.s=4*this.s.c,void this.push(o,e)}}}else e&&f(5)},r}();_e.Decompress=I;return _e})
		const fzstd = self.fzstd;
		const SILENCE = 20000;                          // réseau muet aussi longtemps : on coupe et on recommence
		/* L'empreinte du colis est dans son nom (« jeu-3fa9c1d2e4b5.aec ») : un octet changé en route, et il est refusé. */
		async function verifier(url, octets) {
			const voulu = (/-([0-9a-f]{12})\.aec/.exec(url) || [])[1];
			if (!voulu || !self.crypto || !self.crypto.subtle) { return; }
			const h = new Uint8Array(await self.crypto.subtle.digest('SHA-256', octets));
			let t = '';
			for (let i = 0; i < 6; i++) { t += h[i].toString(16).padStart(2, '0'); }
			if (t !== voulu) { throw new Error('colis abîmé'); }
		}
		/* Une lecture qui ne répond plus ne bloque jamais le jeu. */
		function patienter(promesse, coupe) {
			let m = 0;
			const fin = new Promise((_ok, non) => { m = setTimeout(() => { if (coupe) { coupe.abort(); } non(new Error('réseau muet')); }, SILENCE); });
			return Promise.race([promesse, fin]).finally(() => clearTimeout(m));
		}
		/* Les colis gardés sur l'appareil ne dépassent jamais ce poids : tout ce que demande un héros dans les deux régions y tient,
		 * les autres Légendes et les régions délaissées laissent leur place. Un appareil qui offre peu en garde encore moins. */
		const PLAFOND = 240e6;
		const PART = 0.6;
		async function limite() {
			try { const q = (await self.navigator.storage.estimate()).quota; return q > 0 ? Math.min(PLAFOND, q * PART) : PLAFOND; } catch (e) { return PLAFOND; }
		}
		/* Ramène la réserve sous « poids ». Part d'abord ce que le jeu ne connaît plus, puis ce qui n'a pas servi depuis le plus de
		 * parties, et à égalité ce qui a servi dans le moins de parties : la base du jeu, de toutes les parties, s'en va la dernière. */
		async function alleger(coffre, carnet, poids, garde) {
			const l = [];
			let total = 0;
			for (const q of await coffre.keys()) {
				const x = carnet[q.url.split('/').pop()] || [0, -1, 0];
				total += x[0];
				l.push([q, x]);
			}
			l.sort((a, b) => a[1][1] - b[1][1] || a[1][2] - b[1][2]);
			for (const [q, x] of l) {
				if (total <= poids) { break; }
				if (q.url === garde) { continue; }
				await coffre.delete(q);
				total -= x[0];
			}
			return total;
		}
		async function garder(coffre, url, octets, carnet) {
			const mettre = () => coffre.put(url, new Response(new Blob([octets]), { headers: { 'Content-Type': 'application/octet-stream' } }));
			const place = await limite();
			if (octets.length > place) { return; }              // il n'y tiendra jamais : inutile de vider la réserve pour lui
			try {
				await mettre();
				await alleger(coffre, carnet, place, url);
			} catch (e) {
				/* Appareil plein : un quart de la réserve laisse la place (cela se retélécharge au besoin), une seule fois. */
				try {
					const tout = await alleger(coffre, carnet, Infinity, '');
					await alleger(coffre, carnet, Math.min(tout * 0.75, tout - octets.length), '');
					await mettre();
				} catch (e2) { /* rien ne se garde : le jeu marche quand même */ }
			}
		}
		async function lire(url, avance, carnet) {
			let coffre = null;
			try { coffre = await caches.open(CACHE); } catch (e) { coffre = null; }
			const garde = coffre ? await coffre.match(url).catch(() => null) : null;
			const o = ouvreur((c, s) => fzstd.decompress(c, s));
			if (garde) {
				try {
					const b = new Uint8Array(await garde.arrayBuffer());
					await verifier(url, b);
					avance(b.length);
					o.donner(b);
					return o.finir();
				} catch (e) { await coffre.delete(url).catch(() => null); return lire(url, avance, carnet); }
			}
			const coupe = typeof AbortController !== 'undefined' ? new AbortController() : null;
			const r = await patienter(fetch(url, coupe ? { signal: coupe.signal } : undefined), coupe);
			if (!r.ok) { throw new Error('Téléchargement impossible : ' + url + ' (' + r.status + ')'); }
			const morceaux = [];
			if (r.body && r.body.getReader) {
				const l = r.body.getReader();
				for (;;) {
					const p = await patienter(l.read(), coupe);
					if (p.done) { break; }
					avance(p.value.length);
					morceaux.push(p.value);
					o.donner(p.value);
				}
			} else {
				const b = new Uint8Array(await patienter(r.arrayBuffer(), coupe));
				avance(b.length);
				morceaux.push(b);
				o.donner(b);
			}
			let total = 0;
			for (const m of morceaux) { total += m.length; }
			const tout = new Uint8Array(total);
			total = 0;
			for (const m of morceaux) { tout.set(m, total); total += m.length; }
			await verifier(url, tout);
			const s = o.finir();
			if (coffre) { garder(coffre, url, tout, carnet || {}); }
			return s;
		}
		self.onmessage = async (m) => {
			const { url, nom, menage, oublier, carnet } = m.data;
			if (oublier) {
				/* Le jeu n'a pas pu ouvrir ce colis : on ne le ressort pas du coffre. */
				try { await (await caches.open(CACHE)).delete(oublier); } catch (e) { /* pas de coffre */ }
			}
			if (menage) {
				/* anciens colis (mise à jour du jeu) : retirés de l'appareil */
				try {
					const c = await caches.open(CACHE);
					for (const q of await c.keys()) { if (!menage.includes(q.url.split('/').pop())) { await c.delete(q); } }
					await alleger(c, carnet || {}, await limite(), '');      // une réserve d'avant le plafond, ou un appareil qui offre moins qu'hier
				} catch (e) { /* pas de coffre : rien à ranger */ }
				return;
			}
			let recu = 0, dit = 0;
			for (let essai = 0; ; essai++) {
				try {
					recu = 0;
					const s = await lire(url, (n) => {
						recu += n;
						const t = Date.now();
						if (t - dit > 100) { dit = t; self.postMessage({ nom, recu }); }
					}, carnet);
					self.postMessage({ nom, recu, paquet: s.buffer }, [s.buffer]);
					return;
				} catch (e) {
					if (essai >= 4) { self.postMessage({ nom, erreur: String(e && e.message || e) }); return; }
					self.postMessage({ nom, recu: 0 });              // il est vivant : il recommence
					await new Promise((f) => setTimeout(f, 800 * (1 << essai)));
				}
			}
		};
		return;
	}

	/* ------------------------------------------------------------------------------------------------------------ page */
	const ICI = document.currentScript ? document.currentScript.src : 'colis/colis.js';
	const BASE = ICI.replace(/[^/]*$/, '');
	const DEUX = 2;                                  // colis menés de front
	let manifeste = {}, moteur = null, ouvriers = [];
	const etats = {};                                // 0 rien, 1 en route, 2 arrivé (dans la page), 3 posé pour le jeu, -1 échec
	const recus = {};
	const paquets = {};
	const file = [];
	const attentes = {};
	const poses = [];
	const rates = {};                                // colis que le jeu n'a pas pu ouvrir, et combien de fois
	const tombes = {};                               // colis dont l'ouvrier est tombé
	const MUET = 150000;                             // un ouvrier sans un mot aussi longtemps est remplacé

	function lancer() {
		for (const w of ouvriers) {
			if (w.nom || w.absent || !file.length) { continue; }
			const nom = file.shift();
			w.nom = nom;
			w.vu = Date.now();
			etats[nom] = 1;
			const url = BASE + manifeste[nom].f;
			servir(nom);
			w.t.postMessage(rates[nom] ? { nom, url, carnet: carnet(), oublier: url } : { nom, url, carnet: carnet() });
		}
	}
	/* Carnet d'usage : à quelle partie chaque colis a servi pour la dernière fois, et dans combien de parties. L'ouvrier en a besoin
	 * pour savoir quoi laisser partir quand la réserve de l'appareil est pleine. Sans mémoire du navigateur, il ne vaut que pour cette partie. */
	const CARNET = 'aerion-colis-carnet';
	let usage = { p: 0, u: {} };
	function ouvrir_carnet() {
		try { const c = JSON.parse(localStorage.getItem(CARNET)); if (c && c.p >= 0 && c.u) { usage = c; } } catch (e) { /* illisible : on repart à neuf */ }
		usage.p++;
		for (const nom of Object.keys(usage.u)) { if (!manifeste[nom]) { delete usage.u[nom]; } }
	}
	function servir(nom) {
		const x = usage.u[nom] || (usage.u[nom] = [0, 0]);
		if (x[0] === usage.p) { return; }
		x[0] = usage.p;
		x[1]++;
		try { localStorage.setItem(CARNET, JSON.stringify(usage)); } catch (e) { /* pas de mémoire */ }
	}
	function carnet() {
		const c = {};
		for (const nom of Object.keys(manifeste)) { const x = usage.u[nom] || [0, 0]; c[manifeste[nom].f] = [manifeste[nom].t, x[0], x[1]]; }
		return c;
	}
	/* Un ouvrier tombé ou muet : on en prend un neuf, et son colis repart devant les autres (trois fois ; ensuite le jeu redemande). */
	function embaucher(w) {
		w.t = new Worker(ICI);                         // même adresse que la page, version comprise
		w.absent = false;
		w.t.onmessage = (m) => recevoir(w, m);
		w.t.onerror = (e) => remplacer(w, e && e.message || 'travailleur arrêté');
	}
	function remplacer(w, raison) {
		const nom = w.nom;
		w.nom = '';
		w.absent = true;                               // plus aucun colis pour lui tant que son remplaçant n'est pas là
		w.t.onmessage = null;
		w.t.onerror = null;
		try { w.t.terminate(); } catch (e) { /* déjà parti */ }
		if (nom) {
			tombes[nom] = (tombes[nom] || 0) + 1;
			if (tombes[nom] <= 3) { etats[nom] = 0; file.unshift(nom); } else { tombes[nom] = 0; etats[nom] = -1; finir(nom, raison); }
		}
		setTimeout(() => { embaucher(w); lancer(); }, nom ? 400 : 3000);
	}
	function veiller() {
		const t = Date.now();
		for (const w of ouvriers) { if (w.nom && t - w.vu > MUET) { remplacer(w, 'travailleur muet'); } }
	}
	function finir(nom, erreur) {
		for (const a of attentes[nom] || []) { if (erreur) { a[1](new Error(erreur)); } else { a[0](paquets[nom]); } }
		delete attentes[nom];
	}
	function poser(nom, prendre = false) {
		if (!moteur || !paquets[nom] || etats[nom] !== 2) { return; }
		const debut = performance.now();
		try {
			moteur.copyToFS('/colis/' + nom + '.pck', paquets[nom], prendre);
			if (window.AERION_AJOUTER) { window.AERION_AJOUTER('colis ' + nom, debut); }
		} catch (e) {
			/* plus de place en mémoire : ce colis est repris plus tard, et les autres continuent */
			delete paquets[nom];
			recus[nom] = 0;
			etats[nom] = -1;
			return;
		}
		delete paquets[nom];
		etats[nom] = 3;
		poses.push(nom);
	}
	function recevoir(w, m) {
		const d = m.data;
		w.vu = Date.now();
		if (typeof d.recu === 'number') { recus[d.nom] = d.recu; }      // un vrai zéro compte : le téléchargement a recommencé
		if (d.erreur) { etats[d.nom] = -1; w.nom = ''; finir(d.nom, d.erreur); lancer(); return; }
		if (!d.paquet) { return; }
		w.nom = '';
		etats[d.nom] = 2;
		paquets[d.nom] = d.paquet;
		const sansAttente = !(attentes[d.nom] || []).length;
		finir(d.nom);
		if (d.nom !== 'base') { poser(d.nom, sansAttente); }
		lancer();
	}
	const Colis = {
		commencer(liste) {
			manifeste = liste;
			ouvrir_carnet();
			for (let i = 0; i < DEUX; i++) {
				const w = { nom: '', t: null, vu: 0 };
				embaucher(w);
				ouvriers.push(w);
			}
			setInterval(veiller, 5000);
		},
		/* urgent : passe devant les autres */
		demander(nom, urgent) {
			if (!manifeste[nom] || etats[nom] > 0) { return; }
			const i = file.indexOf(nom);
			if (i >= 0) { if (!urgent) { return; } file.splice(i, 1); }
			if (urgent) { file.unshift(nom); } else { file.push(nom); }
			etats[nom] = 0;
			lancer();
		},
		attendre(nom) {
			if (paquets[nom] || etats[nom] === 3) { return Promise.resolve(paquets[nom]); }      // 3 : le jeu l'a déjà
			return new Promise((ok, non) => { (attentes[nom] = attentes[nom] || []).push([ok, non]); if (!(etats[nom] > 0)) { Colis.demander(nom, true); } });
		},
		/* Le jeu n'a pas pu ouvrir ce colis : on l'oublie partout et on le reprend au serveur. Renvoie le nombre d'échecs. */
		rater(nom) {
			if (!manifeste[nom]) { return 0; }
			rates[nom] = (rates[nom] || 0) + 1;
			try { if (moteur && moteur.rm) { moteur.rm('/colis/' + nom + '.pck'); } } catch (e) { /* déjà retiré */ }
			delete paquets[nom];
			recus[nom] = 0;
			etats[nom] = -1;
			return rates[nom];
		},
		/* Le jeu a quitté la région de ce colis : il l'a effacé de sa mémoire, et le redemandera un jour (gardé sur l'appareil). */
		rendre(nom) { if (etats[nom] === 3) { etats[nom] = 0; recus[nom] = 0; } },
		donner(nom) { const p = paquets[nom]; delete paquets[nom]; etats[nom] = 3; return p; },
		brancher(m) {
			moteur = m;
			for (const nom of Object.keys(paquets)) { poser(nom); }
			setTimeout(() => (ouvriers.find((w) => !w.absent) || ouvriers[0]).t.postMessage({ menage: Object.values(manifeste).map((x) => x.f), carnet: carnet() }), 20000);
		},
		etat(nom) { return manifeste[nom] ? etats[nom] || 0 : -2; },
		recu(nom) { return Math.min(recus[nom] || 0, manifeste[nom] ? manifeste[nom].t : 0); },
		poids(nom) { return manifeste[nom] ? manifeste[nom].t : 0; },
		/* noms des colis posés depuis le dernier appel (lu par core/colis.gd) */
		arrives() { return poses.splice(0).join(','); },
	};
	window.AERION_COLIS = Colis;
})();
