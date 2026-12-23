// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Decode an embedded texture without colour management. The empty space between
// UV charts takes the nearest colour, so block compression and mipmaps do not
// pull black across a seam.
import {dilate} from '../studio/bake.js'
export async function texturePixels(blob,{opaque}){
  const bitmap=await createImageBitmap(blob,{premultiplyAlpha:'none',colorSpaceConversion:'none'})
  const {width,height}=bitmap,canvas=new OffscreenCanvas(width,height)
  const context=canvas.getContext('2d',{willReadFrequently:true})
  context.drawImage(bitmap,0,0);bitmap.close()
  const {data}=context.getImageData(0,0,width,height)
  if(!opaque){
    // Give clear texels the nearest colour, and keep their own alpha.
    const near=data.slice(),words=new Uint32Array(near.buffer)
    for(let i=0;i<words.length;i++)if(!(words[i]>>>24))words[i]=0
    dilate([near],width,height,Infinity)
    for(let i=0;i<data.length;i+=4)data.set(near.subarray(i,i+3),i)
  }else{
    // An untouched texel is transparent, or black in a file without alpha.
    const words=new Uint32Array(data.buffer)
    for(let i=0;i<words.length;i++)if(!(words[i]&0xffffff)||!(words[i]>>>24))words[i]=0
    dilate([data],width,height,Infinity)
    for(let i=3;i<data.length;i+=4)data[i]=255
  }
  return {data,width,height}
}
