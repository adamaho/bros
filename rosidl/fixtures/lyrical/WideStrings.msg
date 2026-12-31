uint8 marker 7
wstring label 'hi'
wstring<=2 bounded 'ok'
wstring[2] fixed ['a,b', '']
wstring<=1[2] bounded_fixed ['x', '']
wstring[] words ['plain words', '']
wstring<=3[] bounded_words ['ab', '']
wstring[<=2] capped ['yes']
wstring<=2[<=2] capped_elements ['no', 'y']
string<=2 narrow 'hi'
