(defun c:Dwuteownik ( / a b c d p1 p2 p3 p4 p5 p6 p7 p8 p9 p10 p11 p12 startPt)
  (setvar "CMDECHO" 0)

  ;; --- 1.1.1 & 1.2.1: TWORZENIE WARSTW ---
  ;; Warstwa dla obrysu (Ocena 3)
  (command "_-layer" "m" "OBRYS_DWUTEOWNIK" "c" "1" "" "") ; Kolor czerwony (1)
  
  ;; Dodatkowa warstwa z inną linią (Ocena 4)
  ;; Próbujemy załadować linię przerywaną przed przypisaniem
  (if (not (tblsearch "ltype" "DASHED"))
    (command "_-linetype" "l" "DASHED" "" "")
  )
  (command "_-layer" "m" "LINIE_POMOCNICZE" "c" "2" "" "l" "DASHED" "" "") ; Kolor żółty (2)

  ;; --- 1.2.2: TWORZENIE STYLU TEKSTOWEGO (Ocena 4) ---
  ;; Styl o nazwie "MOJ_STYL" z czcionką Arial
  (command "_-style" "MOJ_STYL" "arial.ttf" "0" "1" "0" "n" "n")

  ;; --- POBIERANIE DANYCH OD UŻYTKOWNIKA ---
  (setq a (getdist "\nPodaj całkowitą wysokość (a): "))
  (setq b (getdist "\nPodaj szerokość półki (b): "))
  (setq c (getdist "\nPodaj grubość środnika (c): "))
  (setq d (getdist "\nPodaj grubość półki (d): ")) ; Dodatkowy wymiar dla realizmu
  (setq startPt (getpoint "\nWskaż punkt wstawienia (lewy dolny róg): "))

  ;; --- OBLICZENIA PUNKTÓW (Geometria z obrazka) ---
  (setq x0 (car startPt) y0 (cadr startPt))

  (setq p1 startPt)
  (setq p2 (list (+ x0 b) y0))
  (setq p3 (list (+ x0 b) (+ y0 d)))
  (setq p4 (list (+ x0 (/ (+ b c) 2.0)) (+ y0 d)))
  (setq p5 (list (+ x0 (/ (+ b c) 2.0)) (+ y0 (- a d))))
  (setq p6 (list (+ x0 b) (+ y0 (- a d))))
  (setq p7 (list (+ x0 b) (+ y0 a)))
  (setq p8 (list x0 (+ y0 a)))
  (setq p9 (list x0 (+ y0 (- a d))))
  (setq p10 (list (+ x0 (/ (- b c) 2.0)) (+ y0 (- a d))))
  (setq p11 (list (+ x0 (/ (- b c) 2.0)) (+ y0 d)))
  (setq p12 (list x0 (+ y0 d)))

  ;; --- 1.1.3 & 1.2.3: RYSOWANIE (Ocena 3 i 4) ---
  (command "_-layer" "s" "OBRYS_DWUTEOWNIK" "")
  (command "_pline" p1 p2 p3 p4 p5 p6 p7 p8 p9 p10 p11 p12 "_c")

  ;; Dodanie osi symetrii na warstwie pomocniczej (Kreatywność - Ocena 4)
  (command "_-layer" "s" "LINIE_POMOCNICZE" "")
  (command "_line" 
           (list (+ x0 (/ b 2.0)) (- y0 (/ a 10.0))) 
           (list (+ x0 (/ b 2.0)) (+ y0 a (/ a 10.0))) 
           ""
  )

  ;; Opis rysunku nowym stylem (Ocena 4)
  (setq textPt (list (+ x0 (/ b 2.0)) (- y0 (* d 2.0))))
  (command "_text" "s" "MOJ_STYL" "j" "mc" textPt (/ a 10.0) 0 "DWUTEOWNIK STALOWY")

  (setvar "CMDECHO" 1)
  (princ "\nDwuteownik został narysowany pomyślnie.")
  (princ)
)