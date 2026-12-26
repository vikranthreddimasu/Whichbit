const captions = {
  citations: "Open a citation to read the original passage.",
  studio: "Create study guides, quizzes, and slides from your sources.",
  Flashcards: "Review flashcards and check answers against your notes.",
  setup: "Find a model that fits your Mac."
}
const tabs = document.querySelector('.tabs')
const screenImage = document.querySelector('#screen')
tabs.hidden = false
tabs.addEventListener('click', event => {
  const selected = event.target.closest('button')
  if (!selected) return
  const shot = selected.dataset.shot
  for (const button of tabs.children) button.setAttribute('aria-pressed', String(button === selected))
  screenImage.src = '/' + shot + '.webp?v=2'
  screenImage.alt = selected.textContent + ' in Whichbit. ' + captions[shot]
  document.querySelector('#caption').textContent = captions[shot]
})

const viewer = document.querySelector('dialog')
const large = viewer.querySelector('img')
for (const button of document.querySelectorAll('.stage button')) {
  button.addEventListener('click', () => {
    large.src = screenImage.src
    large.alt = screenImage.alt
    viewer.showModal()
    const pan = viewer.querySelector('.pan')
    const focus = {citations: 1, Flashcards: 1, studio: 1, setup: 0.54}
    pan.scrollLeft = (pan.scrollWidth - pan.clientWidth) * (focus[tabs.querySelector('[aria-pressed=true]').dataset.shot] ?? 0)
    pan.scrollTop = 0
  })
}
viewer.addEventListener('click', event => {
  if (event.target === viewer) viewer.close()
})
