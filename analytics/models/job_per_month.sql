SELECT
    date_trunc('month', search_date) AS month,
    search_term as role,
    count(job_id) AS postings
FROM {{ref('job_postings')}}
GROUP BY month, role
order by month, role
