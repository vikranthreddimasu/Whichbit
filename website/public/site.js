const captions = {
  chats: "Keep survey planning and data analysis in separate chats.",
  sources: "Choose which field notes to include across chats.",
  citations: "Read the field entry behind the 12 mm measurement.",
  studio: "Choose a tool or revisit saved work in Studio.",
  briefing: "Review the findings and follow up on open questions.",
  Flashcards: "Test yourself, then check the original passage.",
  setup: "See a model suggestion based on your task and Mac."
}
const tabs = document.querySelector('.tabs')
const screenImage = document.querySelector('#screen')
tabs.hidden = false
tabs.addEventListener('click', event => {
  const selected = event.target.closest('button')
  if (!selected) return
  const shot = selected.dataset.shot
  for (const button of tabs.children) button.setAttribute('aria-pressed', String(button === selected))
  const file = shot + '.webp?v=190-2'
  document.querySelector('picture source').srcset = '/light-' + file
  screenImage.src = '/' + file
  screenImage.alt = selected.textContent + ' in Whichbit. ' + captions[shot]
  document.querySelector('#caption').textContent = captions[shot]
})

const viewer = document.querySelector('dialog')
const large = viewer.querySelector('img')
for (const button of document.querySelectorAll('.stage button')) {
  button.addEventListener('click', () => {
    large.src = screenImage.currentSrc || screenImage.src
    large.alt = screenImage.alt
    viewer.showModal()
    const pan = viewer.querySelector('.pan')
    const focus = {chats: 0, setup: 0.54}
    pan.scrollLeft = (pan.scrollWidth - pan.clientWidth) * (focus[tabs.querySelector('[aria-pressed=true]').dataset.shot] ?? 1)
    pan.scrollTop = 0
  })
}
viewer.addEventListener('click', event => {
  if (event.target === viewer) viewer.close()
})
