// تفاعل بسيط للمعاينة الحية: المفضلة، التنقل، تصفية الأقسام، عدّاد السلة.
document.addEventListener('click', (e) => {
  const heart = e.target.closest('.heart');
  if (heart) {
    heart.classList.toggle('on');
    const path = heart.querySelector('path');
    if (path) path.setAttribute('fill', heart.classList.contains('on') ? 'currentColor' : 'none');
    return;
  }
  const navItem = e.target.closest('.navfloat .it, .dock .it, .orbit-dock .it, .topnav .it');
  if (navItem) {
    const group = navItem.parentElement;
    group.querySelectorAll('.it').forEach((n) => n.classList.remove('on'));
    navItem.classList.add('on');
    return;
  }
  const cat = e.target.closest('.cat');
  if (cat) {
    cat.parentElement.querySelectorAll('.cat').forEach((c) => c.classList.remove('on'));
    cat.classList.add('on');
    return;
  }
  const add = e.target.closest('.addbtn');
  if (add) {
    const badge = document.querySelector('.navfloat .fab .count, .dock .cart .count');
    if (badge) badge.textContent = String(Number(badge.textContent || 0) + 1);
  }
});
