package com.tuempresa.agro.config;

import jakarta.persistence.EntityManager;
import jakarta.persistence.EntityManagerFactory;

import org.springframework.orm.jpa.EntityManagerHolder;
import org.springframework.orm.jpa.JpaTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionSynchronizationManager;

/**
 * Al iniciar cada transacción ejecuta el equivalente a
 * {@code SET LOCAL app.current_cliente_id = '<uuid>'} para que las políticas
 * RLS de PostgreSQL filtren por el cliente autenticado.
 *
 * <p>Al ser LOCAL, el valor muere con la transacción: una conexión devuelta al
 * pool nunca arrastra el tenant de otro request. Si no hay tenant activo se
 * fija vacío explícitamente, y la RLS no deja ver ninguna fila.
 *
 * <p>Requiere {@code spring.jpa.open-in-view=false}: todo acceso a datos debe
 * pasar por una transacción (los repositorios de Spring Data ya lo hacen).
 */
public class TenantAwareJpaTransactionManager extends JpaTransactionManager {

    public TenantAwareJpaTransactionManager(EntityManagerFactory emf) {
        super(emf);
    }

    @Override
    protected void doBegin(Object transaction, TransactionDefinition definition) {
        super.doBegin(transaction, definition);
        String clienteId = TenantContext.clienteActual().map(Object::toString).orElse("");
        EntityManagerHolder holder =
                (EntityManagerHolder) TransactionSynchronizationManager.getResource(obtainEntityManagerFactory());
        EntityManager em = holder.getEntityManager();
        em.createNativeQuery("SELECT set_config('app.current_cliente_id', :cid, true)")
                .setParameter("cid", clienteId)
                .getSingleResult();
    }
}
