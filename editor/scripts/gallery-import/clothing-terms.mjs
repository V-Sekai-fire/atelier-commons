// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Words for clothes, fabrics and colours, and the garment each one becomes here.
// `near` marks a garment of the right kind whose cut differs, so its outfit is partial.
// A rule without a preset is a piece Atelier cannot make yet. First match wins.
const rule=(words,kind,preset,more={})=>({words:new RegExp('\\b(?:'+words+')\\b','i'),kind,preset,...more})
export const pieces=[
  // Carried or worn things that are not clothes.
  rule('bags?|totes?|clutch|purse|backpack|handbag|umbrella|watch|bow \\(weapon\\)|sword|microphone|phone|book','skip'),
  rule('earrings?|studs|ring|rings|bracelets?|bangles?|hair ?(?:clip|pin|tie|band|accessor\\w*)|headband|headdress|tiara|crown|nails?|brooch|anklet|accessor\\w*|jewelry|jewellery','small'),
  rule('sunglasses|glasses|eyewear|goggles','eyes','glasses'),
  rule('beanie|knit hat|knit cap','hat','beanie'),
  rule('hats?|beret|caps?|bonnet|hood|helmet|visor|veil|ears','hat'),
  rule('chokers?','neck','velvetBand'),
  rule('necklaces?|pendant|chain|pearls?','neck','pendant'),
  rule('scarf|scarves|muffler|shawl|stole|neckerchief|necktie|tie|bowtie|bow|ribbon tie','scarf'),
  rule('gloves|mittens|arm warmers','gloves'),
  rule('belts?|sash|obi','belt'),
  // Whole outfits of one piece.
  rule('kimono|yukata|furisode|hakama|hanfu|cheongsam|qipao|china dress|hanbok|dougi|miko','robe-dress'),
  rule('swimsuits?|bikini|swimwear|one-piece swimsuit|leotard|bodysuit|teddy|catsuit','bodysuit'),
  rule('armou?r|costume|suit of armor','armour'),
  rule('jumpsuit|overalls|romper|dungarees','overalls'),
  rule('gown|evening dress|ball gown|wedding dress|long dress|maxi dress','dress','slipDress',{near:true,length:190}),
  rule('plaid dress|checked dress','dress','plaidDress'),
  rule('slip dress|cami(?:sole)? dress|satin dress|lace dress|slip','dress','slipDress'),
  rule('knit dress|sweater dress','dress','slipDress',{near:true,fabric:'rib'}),
  rule('\\w*dress|nightgown|nightdress|negligee|babydoll','dress','slipDress',{near:true}),
  // Outerwear.
  rule('leather jacket|biker jacket|moto(?:rcycle)? jacket|rider jacket|riders','coat','motoJacket'),
  rule('flannel|overshirt','coat','checkShirt'),
  rule('blazer|suit jacket|tailored jacket|suit','blazer'),
  rule('coat|trench|parka|puffer|cape|cloak|poncho|down jacket|fur jacket','long-coat'),
  rule('cardigans?|bolero','cardigan'),
  rule('jackets?|windbreaker|bomber|haori','jacket'),
  rule('vests?|gilet|waistcoat','vest'),
  rule('robe|gown robe|bathrobe|kaftan|cover-?up','robe'),
  rule('apron|pinafore','apron'),
  // Tops.
  rule('hoodies?|sweatshirt|track top','top','hoodie'),
  rule('turtleneck|mock neck|high ?neck|roll ?neck','top','sweater'),
  rule('mesh top|sheer top|fishnet top','base','meshTop'),
  rule('bra|bralette|bustier|corset|bandeau|tube top','bra'),
  rule('camisoles?|tank tops?|halter\\w*|cami','camisole'),
  // The one blouse here is sheer lace. Plain blouses wait for a cut of their own.
  rule('lace (?:\\w+ )*(?:blouse|top)','blouse','laceTie'),
  rule('blouses?','blouse'),
  rule('(?:check|plaid|denim) shirt','coat','checkShirt'),
  rule('t-?shirts?|tees?|short sleeves','top','tourTee',{near:true}),
  rule('long sleeves?|base layer|cut-?and-?sew','top','longTee'),
  rule('shirts?','shirt','checkShirt',{near:true}),
  rule('knits?|sweaters?|knitwear|pullover|jumper|tops?','top','knitCrew'),
  // Below the waist.
  rule('denim shorts|jean shorts|cut-?offs?','bottom','cutoff'),
  rule('shorts|short pants|hot pants|bloomers','bottom','sandShorts',{near:true}),
  rule('jeans|denim pants|denims?|cargo pants','bottom','cargo'),
  rule('leggings|bike shorts','leggings'),
  rule('pants|trousers|slacks|culottes','trousers'),
  rule('briefs|panties|thong|underwear|g-string','briefs'),
  rule('(?:plaid|check\\w*|tartan) (?:\\w+ )*skirt','bottom','plaidMini'),
  rule('pleated (?:\\w+ )*skirt','bottom','pleats'),
  rule('pencil skirt|tight skirt','bottom','pleats',{near:true,length:150}),
  rule('skirts?|skort','bottom','pleats',{near:true}),
  // Legs and feet.
  rule('tights|pantyhose','legs','tights'),
  // One leg garment makes all of these: `band` is the height of its top edge, from just above
  // the knee at 0 to the upper thigh at 140.
  rule('over-?(?:the-?)?knee socks|thigh-?high socks','legs','tights',{band:60,knit:'rib'}),
  rule('knee(?:-?high)? socks','legs','tights',{band:0,knit:'rib'}),
  rule('stockings|thigh-?highs?|garter\\w*','legs','tights',{band:130}),
  rule('socks','legs','tights',{band:0,knit:'rib',near:true}),
  rule('leg warmers|legwear','leg-warmers'),
  rule('boots|booties','feet','boots'),
  rule('high-?tops?|sneakers|trainers|canvas shoes','feet','highTops'),
  rule('sandals|mules|slippers|geta|zori|flip-?flops','sandals'),
  rule('heels?|pumps|stilettos','heels'),
  rule('loafers|mary janes?|ballet flats|flats|oxfords|shoes|brogues','flats'),
  // One word for a whole look, which says no single piece.
  rule('lingerie|pajamas|loungewear|school uniform|serafuku|sailor (?:uniform|collar)|uniform|\\w+ clothes|sportswear|streetwear|maid|nurse|witch|ninja|cheerleader','look')
]
export const main=new Set(['robe-dress','bodysuit','armour','overalls','dress','blazer','jacket','cardigan','top','base','shirt','blouse','camisole','bra','bottom','trousers','leggings','briefs','look','vest','robe'])
const tops=new Set(['top','base','shirt','blouse','coat']),bottoms=new Set(['bottom'])

export const fabricWords=[[/\bleather|patent\b/i,'leather'],[/\bsuede|velvet|corduroy|velour\b/i,'velvet'],[/\bsatin|silk\w*|glossy\b/i,'satin'],[/\blace\b/i,'lace'],
  [/\bdenim\b/i,'denim'],[/\bwool\w*|tweed|cashmere\b/i,'wool'],[/\bribbed|rib\b/i,'rib'],[/\bjersey|cotton\b/i,'jersey']]
// A fabric changes only cloth that can take it. Shoes, jewellery and legwear keep their own.
export const takesFabric=new Set(['dress','bottom','top','coat'])

export const colours=Object.entries({
  'off-white':'#f0ebe0',ivory:'#efe8d8',cream:'#ece2cc',white:'#f1f0ed',pearl:'#ece8e2',oat:'#d8c8ae',oatmeal:'#d8c8ae',beige:'#cdb998',nude:'#d9b79c',champagne:'#dcc49c',sand:'#c9b18a',khaki:'#a3946c',camel:'#b4874f',tan:'#b38a5e',caramel:'#a8703a',cognac:'#8f4f28',
  brown:'#6b4a35',chocolate:'#4a3025',coffee:'#5a4233',mocha:'#7a5c49',espresso:'#3a2a23',taupe:'#8c7c6e',black:'#1c1c1e',charcoal:'#3a3b3e',grey:'#8b8c8f',gray:'#8b8c8f',silver:'#bcbec2',gold:'#c9a458',bronze:'#8f6b3d',
  red:'#a92b30',scarlet:'#b82c2a',crimson:'#8f1f2e',burgundy:'#5e1f2c',wine:'#5a1d2b',maroon:'#54202a',rust:'#a04f2c',orange:'#d2742f',apricot:'#e3a87c',peach:'#eab597',coral:'#dd7a66',yellow:'#e2c14d',mustard:'#b98e2f',lemon:'#ecd96f',
  pink:'#e3a3b1',rose:'#c7808a',blush:'#e6bfc0',magenta:'#b53a78',purple:'#6d4a86',lavender:'#b6a5d0',lilac:'#bda9cd',violet:'#6f55a0',plum:'#5c3450',
  blue:'#4b6c9d',navy:'#232c44','light blue':'#a4bfd9','sky blue':'#9cc0de','haze blue':'#8398ab','ice blue':'#c3d6e2',denim:'#51647f',teal:'#2f6b6e',turquoise:'#4aa7a5',aqua:'#7cc3c4',mint:'#a9d3bf',green:'#4d7350',olive:'#66683c',sage:'#9caa8b',emerald:'#1f6a4d','olive green':'#66683c','dark green':'#2c4a37','dark brown':'#40291f','light brown':'#9a7654','deep brown':'#40291f','light grey':'#bfc0c2','dark grey':'#4d4e52','rose gold':'#c08b7d'
}).sort((a,b)=>b[0].length-a[0].length).map(([name,value])=>[new RegExp('\\b'+name.replace(' ','[ -]')+'\\b','i'),value])

const lengths=[[/\b(?:maxi|floor-length|ankle-length)\b/i,250],[/\b(?:midi|knee-length|long)\b/i,180],[/\bmicro\b/i,85],[/\b(?:mini|short)\b/i,100]]
export const slotOf=preset=>preset

export function readPiece(text){
  const found=pieces.find(p=>p.words.test(text))
  if(!found)return {text,kind:'unknown'}
  // "denim" and "gold" can be the thing itself, so read the colour from what is left of it.
  const colour=colours.find(([re])=>re.test(text))?.[1]??null
  const fabric=found.fabric??fabricWords.find(([re])=>re.test(text))?.[1]??null
  const length=lengths.find(([re])=>re.test(text))?.[1]??found.length??null
  return {text,kind:found.kind,preset:found.preset,near:!!found.near,band:found.band,knit:found.knit,colour,fabric:takesFabric.has(found.kind)?fabric:null,length:['dress','bottom'].includes(found.kind)&&!['cargo','cutoff','sandShorts'].includes(found.preset)?length:null}
}

// Pieces in dressing order, one to a slot.
const order=['legs','bottom','base','dress','top','blouse','shirt','coat','feet','neck','eyes','hat']
export function dress(texts){
  const read=texts.flatMap(t=>t.split(/\s+(?:and|with|over|&)\s+/i)).map(t=>t.trim()).filter(Boolean).map(readPiece)
  const used=new Set(),kept=[],missing=[]
  let near=false
  for(const p of read){
    if(p.kind==='skip'||p.kind==='small'||p.kind==='unknown')continue
    if(!p.preset){missing.push(p.kind);continue}
    const slot=['blouse','shirt'].includes(p.kind)?'top':p.kind
    if(used.has(slot))continue
    used.add(slot);kept.push(p);near||=p.near
  }
  const covered=used.has('dress')||[...used].some(k=>tops.has(k))&&[...used].some(k=>bottoms.has(k))
  kept.sort((a,b)=>order.indexOf(a.kind)-order.indexOf(b.kind))
  return {read,pieces:kept,missing,near,covered,partial:near||missing.length>0}
}
export function garments(list){
  return list.map(p=>{
    const edits=[]
    // A preset's own colour belongs to its own look. Unnamed colours turn a quiet charcoal.
    const colour=p.colour??(['bottom','dress','top','coat'].includes(p.kind)?'#3a3b3e':null)
    if(colour)edits.push({region:'whole',group:'material',property:'color',value:colour})
    if(p.band!==undefined)edits.push({region:'band',group:'fit',property:'highTop',value:false},{region:'band',group:'fit',property:'height',value:p.band})
    if(p.knit)edits.push({region:'whole',group:'material',property:'opacity',value:1})
    if(p.length&&p.length!==100)edits.push({region:'whole',group:'fit',property:'length',value:p.length})
    return {preset:p.preset,...(p.fabric??p.knit?{fabric:p.fabric??p.knit}:{}),edits}
  })
}
