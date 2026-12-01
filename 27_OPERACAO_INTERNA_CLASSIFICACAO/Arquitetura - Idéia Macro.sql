"GP-937 961408 1123484 1253160 1579745 2013119 Personalização no histórico do produto

Ideia Macro
- Criar uma configuracao se ira usar o catalogo de COIS para  para dados historicos
- Criar configuracao para definir os COIS que serao usados para montar as Somas (qtds e valores) de compras e vendas

        
1) Criar tabela OPERACAO_INTERNA_CLASSIFICACAO        
        1.1) Scripts anexo 
2) Criar script de ROLL-OUT para OPERACAO_INTERNA_CLASSIFICACAO
        2.1) Criar a lista de COIS que estariam considerando atualmente (nas regras atuais da sp_processa_saldo). 
                2.1.1) Com exceção do FLAGVENDAANTECIPADA que é marcado em tela no momento do processo se é uma venda antecipada.
                2.1.2) Todas as outras validações conseguiríamos transferir para criar esse de/para
        2.2) Scripts anexos
3) Criar CONFIG_ATRIBUTO 
        3.1) Criar uma configuracao para ativar o novo calculo da SP_PROCESSA_SALDO usando os cois do topico 1
4) Alterar configuracoes gerais
        4.1) Criar opcao Historico Compra/Venda 
                4.1.1) Seguir prototipo do doc visao HU001
                4.1.2) Sera o CRUD para o topico 1 e para o atributo do topico 3
        4.2) Habilitar somente para usuario CISS a possiblidade de editar o topico 3
        4.3) Permitir editar o topico 1
        4.4) Guardar em Alteracoes Logadas qq mudanca
        4.5) Criar um alerta ao tentar gravar informando o usuario se deseja continuar 
                4.5.1) Porque qq mudanca precisara reprocessar o estoque (tera de rodar o reprocessador de saldo manualmente) 
                        4.5.1.1) inclusive INSERT e DELETE na tabela 1        
5) Criar processo “Ocultar “histórico de compra e venda mensal” na tela de informações do produto”
6) Alterar tela de informacoes de produtos
        6.1) Validar o processo do topico 5 
                6.1.1) Ocultar o historico
7) Tera de testar regressao 
        7.1) O objetivo é validar se o script do topico 2 ira garantir que os valores na consulta continuarao iguais 
                7.1.1) Ou seja, ao atualizar o script do sqlexec os valores da hist. compra e venda deverão teoricamente ser iguais de antes do sqlexec
                7.1.2) Nestes testes pode-se detectar COIS que precisem de ajuste na tabela 1 e com isso tera de ajustar o script do topico 1.1



"