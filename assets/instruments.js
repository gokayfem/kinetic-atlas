// Analytic predictions for the selected control setting, in curriculum order.
// Ratios use the reference setting named on the instrument.
const rad = Math.PI / 180;
const gravity = 9.81;
const instruments = [
 ['Distance in 0.50 s','m',v=>.5*v],
 ['Distance in the first second','m',a=>.5*a],
 ['Time to fall 4.52 m','s',g=>Math.sqrt(2*4.52/g)],
 ['Horizontal range at 8.6 m/s','m',angle=>8.6**2*Math.sin(2*angle*rad)/gravity],
 ['Inward acceleration at 2.45 m','m/s²',omega=>2.45*omega**2],
 ['Unbounded-track stopping distance','m',mu=>mu===0?'∞':4**2/(2*mu*gravity)],
 ['Acceleration under 12 N','m/s²',m=>12/m],
 ['Downslope acceleration from rest','m/s²',angle=>Math.tan(angle*rad)<=.4?0:gravity*(Math.sin(angle*rad)-.3*Math.cos(angle*rad))],
 ['Equilibrium extension of the spring','m',k=>2*gravity/k],
 ['Limiting fall speed','m/s',cd=>Math.sqrt(2*2*gravity/(1.225*cd*.25))],
 ['Exit speed after 4 m','m/s',force=>Math.sqrt(2*force*4/2)],
 ['Speed at the bottom','m/s',height=>Math.sqrt(2*gravity*height)],
 ['Striker velocity after contact','m/s',ratio=>3.2*(ratio-1)/(ratio+1)],
 ['Speed of the joined sleds','m/s',m=>2*3.6/(2+m)],
 ['First rebound height / release height','%',e=>100*e**2],
 ['Torque from the right load at level','N·m',r=>3*gravity*r],
 ['Angular acceleration','rad/s²',r=>2/(.25+2*r**2)],
 ['Angular speed at the selected radius','rad/s',r=>2.4/(.2+1.6*r**2)],
 ['Closest / farthest orbital speed','×',e=>(1+e)/(1-e)],
 ['Primary distance from center / separation','%',q=>100*q/(1+q)],
 ['Small-angle period','s',L=>2*Math.PI*Math.sqrt(L/gravity)],
 ['Frequency of the 1 kg oscillator','Hz',k=>Math.sqrt(k)/(2*Math.PI)],
 ['Response regime','',z=>z===1?'Critical':z>1?'Overdamped':z===0?'Undamped':'Underdamped'],
 ['Displacement lag behind drive','°',r=>Math.atan2(.24*r,1-r*r)/rad],
 ['Normal-mode frequency difference','Hz',k=>(Math.sqrt(16+2*k)-4)/(2*Math.PI)],
 ['Wavelength at 3.2 m/s','m',f=>3.2/f],
 ['Interior nodes','',n=>n-1],
 ['Source separation / wavelength','×',d=>d/.72],
 ['Time between loudness peaks','s',df=>1/df],
 ['Wavefront regime','',m=>m<1?'Subsonic':m===1?'Sonic':'Supersonic'],
 ['Excess pressure at the nozzle','kPa',h=>gravity*h],
 ['Submerged volume fraction','%',rho=>100*Math.min(1,rho/1000)],
 ['Throat speed / inlet speed','×',d=>1/d**2],
 ['Diffusion time relative to α = 20 mm²/s','×',alpha=>20/alpha],
 ['RMS speed relative to 300 K','×',T=>Math.sqrt(T/300)],
 ['Force relative to a 2 cm gap','×',r=>4/r**2],
 ['Dipole moment relative to a 1 cm gap','×',d=>d],
 ['Field relative to a 1 cm gap','×',d=>1/d],
 ['Supply voltage reached after 1.0 s','%',tau=>100*(1-Math.exp(-1/tau))],
 ['Orbit radius relative to 1 T','×',B=>1/B],
 ['Reflected angle from the normal','°',angle=>angle],
 ['Angle inside the slab','°',n=>Math.asin(Math.sin(50*rad)/n)/rad],
 ['Transmitted angle in air','',angle=>1.5*Math.sin(angle*rad)>1?'Total internal reflection':(Math.asin(1.5*Math.sin(angle*rad))/rad).toFixed(1)+'°'],
 ['Signed image distance','m',d=>Math.abs(d-1)<1e-7?'∞':d/(d-1)],
 ['First bright fringe from the axis','mrad',d=>1000*Math.asin(.000532/d)],
 ['Peak wavelength','nm',T=>2897772/T],
 ['Maximum photoelectron energy','',f=>.41356677*f<2.28?'Below threshold':(.41356677*f-2.28).toFixed(2)+' eV'],
 ['Moving / stationary tick interval','×',beta=>1/Math.sqrt(1-beta*beta)],
 ['Wavelength / ring radius','×',p=>2*Math.PI/p],
 ['Expected surviving fraction after 4 s','%',tHalf=>100*2**(-4/tHalf)]
];
function instrumentReadout(id,value){
 const [label,unit,evaluate]=instruments[id],v=evaluate(value);
 const display=typeof v==='number'?Number(v.toFixed(3)).toLocaleString('en-US',{maximumSignificantDigits:4}):v;
 setText('instrument-label',label);setText('instrument-value',display+(unit?' '+unit:''));
}
