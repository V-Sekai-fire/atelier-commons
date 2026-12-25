// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Lay pictures side by side for looking at: sheet(page, [[file, ...], ...], out).
import {readFile,writeFile} from 'node:fs/promises'
export async function sheet(browserPage,rows,out,height=360){
  const page=await browserPage.context().newPage()
  try{
    const cells=await Promise.all(rows.map(async row=>'<div>'+(await Promise.all(row.map(async file=>
      `<img height=${height} src="data:image/${file.endsWith('webp')?'webp':'png'};base64,${(await readFile(file)).toString('base64')}">`))).join('')+'</div>'))
    await page.setContent('<body style="margin:0;background:#888;width:max-content">'+cells.join(''))
    await page.waitForFunction(()=>[...document.images].every(i=>i.complete))
    await writeFile(out,await page.locator('body').screenshot())
  }finally{await page.close()}
}
