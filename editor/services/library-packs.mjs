// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Pins of the parametric library packs in the library-v2 release. The build
// writes library-packs.json; the packs themselves never enter the repository.
import pins from './library-packs.json' with {type:'json'}

export const packTag='library-v2'
export const packRepository='V-Sekai-fire/atelier-commons'
export const packAssets={main:'library.oci.tar.gz',adult:'library-adult.oci.tar.gz'}
// The browser sends this only after the reader has confirmed their age.
export const adultHeader='x-atelier-adult'
export const adultValue='confirmed'
export const adultPrefix='library/adult/'
export const packPath=pack=>(pack.adult?adultPrefix:'library/')+pack.sha256
export const libraryPacks=Object.freeze(pins.packs.map(pack=>Object.freeze({...pack})))
export const adultAllowed=(path,headers)=>!path.startsWith(adultPrefix)||headers[adultHeader]===adultValue
