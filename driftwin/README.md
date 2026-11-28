# driftwin

Бесконечный холст для окон Windows в духе [driftwm](https://github.com/malbiruk/driftwm),
но «посередине»: без собственного композитора и без WPF/PowerShell-обвязки —
чистый Win32/C, один .exe ~100 КБ, ~5 МБ RAM, ~0% CPU в простое.

## Как это работает
- Композитинг остаётся у штатного DWM (окна рендерят сами, GPU не тратится).
- Процесс держит виртуальный «холст»: у каждого окна есть координаты на canvas,
  экран — камера (pan + zoom) над ним. Камера применяется через SetWindowPos,
  поэтому при zoom=1 окна в нативном разрешении и полностью интерактивны.
- Всё событийное: WinEvent-хуки + таймеры, которые тикают только во время
  перетаскивания/анимации.

## Фичи (портировано из driftwm)
- pan: mod+drag по обоям (с инерцией `drift`), mod+стрелки, колесо
- zoom: mod+колесо под курсором, mod+=/-/0, zoom-to-fit (mod+w)
- snap-together при перетаскивании: gap / distance / break_force / corners
- snap-кластеры: тянешь одно окно — соседние прилипшие едут вместе с ним
- авто-раскладка новых окон рядом со сфокусированным (place-next-to-focus)
- focus-nearest (mod+hjkl), move-to-snap (mod+shift+hjkl), center (mod+c)
- alt+tab поверх MRU с подсветкой и догоном камеры
- bookmarks (mod+b <цифра>, mod+shift+b <цифра>)
- сохранение геометрии холста при выходе (session.dat)
- конфиг config.toml с теми же именами ключей, что в driftwm reference

## Сборка (на Windows)
```bat
build.bat
```
Нужен любой C-компилятор: Visual Studio Build Tools (cl.exe) или MinGW-w64 (gcc).
Результат: build\driftwin.exe. Запускать без админа. Выход: mod+shift+q.
