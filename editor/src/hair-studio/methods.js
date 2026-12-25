// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The ways to make a hairstyle, in the order the panel offers them. A new
// character starts on the first. The choice is saved as look.hairMethod.
export const hairMethods={mesh:'Hair mesh',library:'Library',generate:'Generate'}
export const defaultHairMethod='mesh'
export const knownHairMethod=id=>typeof id==='string'&&Object.hasOwn(hairMethods,id)
