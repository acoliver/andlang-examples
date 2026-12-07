10 OPTION BASE 1
20 DIM A(3, 3)
30 FOR I = 1 TO 3: FOR J = 1 TO 3: A(I, J) = I * J: NEXT J: NEXT I
40 PRINT A(2, 3)
50 DIM S$(2)
60 S$(1) = "one": S$(2) = "two"
70 PRINT S$(1) + " " + S$(2)
80 END