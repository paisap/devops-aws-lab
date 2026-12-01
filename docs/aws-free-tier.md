# AWS Free Tier — criterios del laboratorio

Free Tier no significa que todo recurso sea gratuito. Comprueba el plan y condiciones de **tu cuenta**, la región y las tarifas actuales. Estas prácticas no prometen créditos ni equivalen a completar actividades promocionales de AWS.

## Regla de costo

- La elegibilidad, cuotas y vencimientos dependen de las condiciones de AWS. No extrapoles beneficios de otra cuenta.
- Las cuentas de pago pueden generar cargos; tener créditos no convierte un servicio en gratuito permanentemente.
- La facturación puede actualizarse con retraso. Un presupuesto no bloquea por sí solo el gasto; los presupuestos de esta práctica ni siquiera configuran alertas.
- Antes de aplicar: identificar componentes facturables, estimar duración y cantidad, revisar plan y obtener aprobación. Destruir también requiere aprobación.

## Componentes de las cinco prácticas

| Práctica | Estimación y componentes |
|---|---|
| DynamoDB | Casi cero vacía; solicitudes y almacenamiento bajo demanda se facturan según región. |
| Bedrock | Perfil sin cargo de creación; tokens facturables. Verify hace tres invocaciones reales por perfil, estimadas en < 0,00003 USD para las llamadas cortas de Nova Micro. |
| EC2 | En `us-east-2`: `t3.micro` ~0,0104 USD/h + IPv4 ~0,005 USD/h + gp3 de 8 GB ~0,0011 USD/h = ~0,0165 USD/h. Transferencia y otros extras se calculan aparte. |
| Budgets | Presupuestos de seguimiento de 5 USD sin alertas ni acciones: sin cargo por esta configuración. |
| Lambda | Sin cómputo en reposo; solicitudes, duración, logs y transferencia. Una URL pública puede recibir tráfico ajeno. |
| Base persistente | S3 cobra almacenamiento, versiones y solicitudes del estado. IAM no cobra por crear roles, pero los recursos autorizados sí pueden cobrar. |

Son referencias orientativas del diseño, no una cotización vigente ni gasto medido de una cuenta. Multiplica por cantidad y duración; revisa las tarifas oficiales antes de operar.

## Antes y después de cada práctica

1. Acordar tipo, región, nombre, cantidad y duración.
2. Revisar tarifas oficiales y acceso regional; explicar qué podría facturar.
3. Presentar plan y costo; esperar aprobación de apply.
4. Verificar el recurso y planificar su retirada.
5. Con aprobación, destruir y comprobar el resultado. Revisar más tarde facturación y recursos persistentes.

## Fuentes oficiales

- [Free Tier](https://aws.amazon.com/free/) y [preguntas frecuentes](https://aws.amazon.com/free/free-tier-faqs/).
- [DynamoDB](https://aws.amazon.com/dynamodb/pricing/on-demand/).
- [Bedrock](https://aws.amazon.com/bedrock/pricing/).
- [EC2](https://aws.amazon.com/ec2/pricing/on-demand/), [EBS](https://aws.amazon.com/ebs/pricing/) e [IPv4](https://aws.amazon.com/vpc/pricing/).
- [Budgets](https://aws.amazon.com/aws-cost-management/aws-budgets/pricing/).
- [Lambda](https://aws.amazon.com/lambda/pricing/), [CloudWatch](https://aws.amazon.com/cloudwatch/pricing/) y [S3](https://aws.amazon.com/s3/pricing/).
